import SwiftUI
import XiaoyaCore
import XiaoyaPlatform

/// Reusable right-hand Generative UI report canvas used by the standalone resizable Workbench window.
/// Adapts smoothly between standard windows (compact single-column) and fullscreen/wide displays (balanced 2-column grid).
struct ChinesePhotoGradingRightCanvas: View {
    let state: ChineseAIGradingVisualState
    let brandGreen: Color
    let ink: Color
    let muted: Color
    @Binding var selectedDimKey: String?
    @Binding var highlightedPinId: String?
    let showRawReasoning: Bool

    var body: some View {
        GeometryReader { geo in
            let isWide = geo.size.width >= 760
            ScrollView {
                VStack(alignment: .leading, spacing: isWide ? 14 : 10) {
                    switch state.mode {
                    case .scoreHandwriting:
                        HandwritingScoreOverviewWidget(
                            state: state,
                            brandGreen: brandGreen,
                            ink: ink,
                            muted: muted,
                            compact: !isWide
                        )
                        HandwritingDimensionMatrixWidget(
                            dimensions: state.dimensions,
                            isScanning: state.isScanning,
                            brandGreen: brandGreen,
                            ink: ink,
                            muted: muted,
                            isWide: isWide,
                            selectedDimKey: $selectedDimKey
                        )

                        if isWide {
                            // Wide/fullscreen: place Tomorrow's Fix Char side-by-side with Best Chars + Parent Coach
                            HStack(alignment: .top, spacing: 14) {
                                if let fix = state.fixChar, !fix.char.isEmpty {
                                    HandwritingTianzigeFixWidget(
                                        fix: fix,
                                        brandGreen: brandGreen,
                                        ink: ink,
                                        muted: muted,
                                        onSelectPin: { highlightedPinId = "fix-\(fix.char)" }
                                    )
                                    .frame(maxWidth: .infinity)
                                }
                                VStack(alignment: .leading, spacing: 12) {
                                    if !state.bestChars.isEmpty {
                                        HandwritingBestCharsWidget(
                                            bestChars: state.bestChars,
                                            brandGreen: brandGreen,
                                            ink: ink,
                                            muted: muted,
                                            stacked: true,
                                            onSelectPin: { id in highlightedPinId = id }
                                        )
                                    }
                                    if !state.parentTip.isEmpty {
                                        HandwritingParentCoachWidget(
                                            tip: state.parentTip,
                                            brandGreen: brandGreen,
                                            ink: ink
                                        )
                                    }
                                }
                                .frame(maxWidth: .infinity)
                            }
                        } else {
                            if let fix = state.fixChar, !fix.char.isEmpty {
                                HandwritingTianzigeFixWidget(
                                    fix: fix,
                                    brandGreen: brandGreen,
                                    ink: ink,
                                    muted: muted,
                                    onSelectPin: { highlightedPinId = "fix-\(fix.char)" }
                                )
                            }
                            if !state.bestChars.isEmpty {
                                HandwritingBestCharsWidget(
                                    bestChars: state.bestChars,
                                    brandGreen: brandGreen,
                                    ink: ink,
                                    muted: muted,
                                    stacked: false,
                                    onSelectPin: { id in highlightedPinId = id }
                                )
                            }
                            if !state.parentTip.isEmpty {
                                HandwritingParentCoachWidget(
                                    tip: state.parentTip,
                                    brandGreen: brandGreen,
                                    ink: ink
                                )
                            }
                        }

                    case .gradeDictation:
                        DictationGenerativeBoardWidget(
                            state: state,
                            brandGreen: brandGreen,
                            ink: ink,
                            muted: muted,
                            onSelectPin: { id in highlightedPinId = id }
                        )

                    case .extractWords:
                        ExtractedWordsGenerativeWidget(
                            state: state,
                            brandGreen: brandGreen,
                            ink: ink,
                            muted: muted
                        )
                    }

                    if showRawReasoning && !state.thinkingText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Label("AI 原始分析记录", systemImage: "brain.head.profile")
                                .font(.system(size: 11.5, weight: .bold, design: .rounded))
                                .foregroundStyle(muted)
                            Text(XiaoyaTextSanitizer.clean(state.thinkingText))
                                .font(.system(size: 11.5, weight: .medium, design: .rounded))
                                .foregroundStyle(ink.opacity(0.75))
                                .lineSpacing(3.5)
                                .textSelection(.enabled)
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.white, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(ink.opacity(0.08), lineWidth: 1))
                    }
                }
                .padding(.trailing, 4)
            }
        }
    }
}

/// Full dual-column Generative UI overlay for Chinese photo grading.
/// Replaces linear text streams with visual gauges, 5-axis radar chart, Tianzige geometric guide,
/// iconographic dimension cards, and compact parent coaching cards.
struct ChinesePhotoGradingGenerativeOverlay: View {
    let state: ChineseAIGradingVisualState
    let brandGreen: Color
    let ink: Color
    let muted: Color
    let onCancel: () -> Void
    let onConfirm: () -> Void

    @State private var selectedDimKey: String? = nil
    @State private var highlightedPinId: String? = nil
    @State private var showRawReasoning: Bool = false

    var body: some View {
        ZStack {
            Color.black.opacity(0.34)
                .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))

            VStack(spacing: 0) {
                headerBar
                Divider().opacity(0.5)

                HStack(alignment: .top, spacing: 18) {
                    ChinesePhotoScanStageView(
                        state: state,
                        brandGreen: brandGreen,
                        ink: ink,
                        muted: muted,
                        highlightedPinId: $highlightedPinId
                    )
                    .frame(width: 330)

                    rightGenerativeCanvas
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .padding(18)
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                Divider().opacity(0.5)
                footerBar
            }
            .frame(maxWidth: 960, maxHeight: 620)
            .background(Color(red: 0.985, green: 0.985, blue: 0.976), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .stroke(Color.white.opacity(0.8), lineWidth: 1.2)
            )
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .shadow(color: .black.opacity(0.22), radius: 28, y: 12)
            .padding(22)
        }
    }

    private var headerBar: some View {
        HStack(spacing: 10) {
            Image(systemName: state.isScanning ? "viewfinder" : (state.errorMessage == nil ? "checkmark.seal.fill" : "exclamationmark.triangle.fill"))
                .font(.system(size: 15.5, weight: .semibold))
                .foregroundStyle(state.errorMessage != nil ? Color.orange : brandGreen)
                .frame(width: 28, height: 28)
                .background((state.errorMessage != nil ? Color.orange : brandGreen).opacity(0.12), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

            VStack(alignment: .leading, spacing: 2) {
                Text(headerTitle)
                    .font(.system(size: 15.5, weight: .bold, design: .rounded))
                    .foregroundStyle(ink)
                Text(state.stageLabel)
                    .font(.system(size: 11.5, weight: .medium, design: .rounded))
                    .foregroundStyle(muted)
                    .lineLimit(1)
            }

            Spacer()

            if state.mode == .scoreHandwriting && state.anchorCountUsed > 0 {
                XiaoyaStatusBadge(text: "已对齐 \(state.anchorCountUsed) 条锚点", symbol: "slider.horizontal.3", tint: brandGreen)
            }

            if !state.thinkingText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        showRawReasoning.toggle()
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "doc.text.magnifyingglass")
                            .font(.system(size: 10.5, weight: .semibold))
                        Text(showRawReasoning ? "收起原始分析" : "原始分析")
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                    }
                    .foregroundStyle(muted)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(ink.opacity(0.06), in: Capsule())
                }
                .buttonStyle(.plain)
                .xiaoyaPointerHover()
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 13)
        .background(Color.white.opacity(0.92))
    }

    private var rightGenerativeCanvas: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                switch state.mode {
                case .scoreHandwriting:
                    HandwritingScoreOverviewWidget(
                        state: state,
                        brandGreen: brandGreen,
                        ink: ink,
                        muted: muted
                    )
                    HandwritingDimensionMatrixWidget(
                        dimensions: state.dimensions,
                        isScanning: state.isScanning,
                        brandGreen: brandGreen,
                        ink: ink,
                        muted: muted,
                        selectedDimKey: $selectedDimKey
                    )
                    if let fix = state.fixChar, !fix.char.isEmpty {
                        HandwritingTianzigeFixWidget(
                            fix: fix,
                            brandGreen: brandGreen,
                            ink: ink,
                            muted: muted,
                            onSelectPin: { highlightedPinId = "fix-\(fix.char)" }
                        )
                    }
                    if !state.bestChars.isEmpty {
                        HandwritingBestCharsWidget(
                            bestChars: state.bestChars,
                            brandGreen: brandGreen,
                            ink: ink,
                            muted: muted,
                            onSelectPin: { id in highlightedPinId = id }
                        )
                    }
                    if !state.parentTip.isEmpty {
                        HandwritingParentCoachWidget(
                            tip: state.parentTip,
                            brandGreen: brandGreen,
                            ink: ink
                        )
                    }

                case .gradeDictation:
                    DictationGenerativeBoardWidget(
                        state: state,
                        brandGreen: brandGreen,
                        ink: ink,
                        muted: muted,
                        onSelectPin: { id in highlightedPinId = id }
                    )

                case .extractWords:
                    ExtractedWordsGenerativeWidget(
                        state: state,
                        brandGreen: brandGreen,
                        ink: ink,
                        muted: muted
                    )
                }

                if showRawReasoning && !state.thinkingText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Label("AI 原始分析记录", systemImage: "brain.head.profile")
                            .font(.system(size: 11.5, weight: .bold, design: .rounded))
                            .foregroundStyle(muted)
                        Text(XiaoyaTextSanitizer.clean(state.thinkingText))
                            .font(.system(size: 11, weight: .medium, design: .rounded))
                            .foregroundStyle(ink.opacity(0.75))
                            .lineSpacing(3)
                            .textSelection(.enabled)
                    }
                    .padding(11)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.white.opacity(0.82), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(ink.opacity(0.08), lineWidth: 1))
                }
            }
            .padding(.trailing, 4)
        }
    }

    private var footerBar: some View {
        HStack(spacing: 10) {
            if state.isScanning {
                ProgressView(value: state.progress, total: 1.0)
                    .tint(brandGreen)
                    .frame(maxWidth: 210)
                Text("\(Int((state.progress * 100).rounded()))%")
                    .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(muted)
            } else if let err = state.errorMessage {
                Text(err)
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundStyle(Color.red.opacity(0.85))
                    .lineLimit(2)
            } else if let total = state.aiTotal, state.mode == .scoreHandwriting {
                let fivePt = String(format: "%.1f", Double(total) / 5.0)
                Text("评估完成：\(total) / 25 分（\(fivePt) 分制）")
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .foregroundStyle(ink)
            } else if state.mode == .gradeDictation && state.isComplete {
                let wrongCount = state.gradedWords.filter(\.isWrong).count
                let correctCount = max(0, state.gradedWords.count - wrongCount)
                Text("已批改 \(state.gradedWords.count) 词 · 正确 \(correctCount) · 待订正 \(wrongCount)")
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .foregroundStyle(ink)
            } else if state.mode == .extractWords && state.isComplete {
                Text("共识取 \(state.extractedCandidates.count) 个词语")
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .foregroundStyle(ink)
            }

            Spacer()

            if state.isScanning {
                Button("取消", action: onCancel)
                    .buttonStyle(ChineseSoftPillButtonStyle(tint: muted))
            } else if state.errorMessage != nil {
                Button("关闭", action: onCancel)
                    .buttonStyle(ChineseSoftPillButtonStyle(tint: muted))
                Button(fallbackButtonTitle, action: onConfirm)
                    .buttonStyle(XiaoyaPrimaryButtonStyle(accent: brandGreen))
            } else {
                Button("取消", action: onCancel)
                    .buttonStyle(ChineseSoftPillButtonStyle(tint: muted))
                Button(confirmButtonTitle, action: onConfirm)
                    .buttonStyle(XiaoyaPrimaryButtonStyle(accent: brandGreen))
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(Color.white.opacity(0.92))
    }

    private var headerTitle: String {
        switch state.mode {
        case .extractWords: return "课本拍照识词"
        case .gradeDictation: return "默写纸 AI 视觉批改"
        case .scoreHandwriting: return "硬笔写字视觉诊断报告"
        }
    }

    private var confirmButtonTitle: String {
        switch state.mode {
        case .extractWords: return "确认并加入词库"
        case .gradeDictation: return "去核对批改结果"
        case .scoreHandwriting: return "确认分数去自检"
        }
    }

    private var fallbackButtonTitle: String {
        switch state.mode {
        case .extractWords: return "手动输入词语"
        case .gradeDictation: return "切换手动批改"
        case .scoreHandwriting: return "切换手动自评"
        }
    }
}

// MARK: - Widget 1: 25-pt Animated Circular Gauge + 5-Axis Radar Chart

private struct HandwritingScoreOverviewWidget: View {
    let state: ChineseAIGradingVisualState
    let brandGreen: Color
    let ink: Color
    let muted: Color
    var compact: Bool = false

    private var totalScore: Int { state.aiTotal ?? 0 }
    private var gaugeRatio: Double { min(1.0, max(0.0, Double(totalScore) / 25.0)) }

    var body: some View {
        let gaugeSize: CGFloat = compact ? 76 : 92
        HStack(spacing: compact ? 12 : 16) {
            // Left: 25-pt circular gauge + 5-pt badge
            VStack(spacing: 6) {
                ZStack {
                    Circle()
                        .stroke(ink.opacity(0.08), lineWidth: compact ? 8.5 : 10)
                    Circle()
                        .trim(from: 0, to: state.aiTotal != nil ? gaugeRatio : (state.isScanning ? 0.12 : 0))
                        .stroke(
                            brandGreen,
                            style: StrokeStyle(lineWidth: compact ? 8.5 : 10, lineCap: .round)
                        )
                        .rotationEffect(.degrees(-90))
                        .animation(.spring(response: 0.6, dampingFraction: 0.78), value: totalScore)

                    VStack(spacing: 0) {
                        if let total = state.aiTotal {
                            Text("\(total)")
                                .font(.system(size: compact ? 23 : 28, weight: .heavy, design: .rounded))
                                .foregroundStyle(ink)
                                .contentTransition(.numericText())
                            Text("/ 25 分")
                                .font(.system(size: 9.5, weight: .bold, design: .rounded))
                                .foregroundStyle(muted)
                        } else {
                            Image(systemName: "viewfinder")
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundStyle(brandGreen)
                            Text("扫描中")
                                .font(.system(size: 10, weight: .semibold, design: .rounded))
                                .foregroundStyle(muted)
                        }
                    }
                }
                .frame(width: gaugeSize, height: gaugeSize)

                if let total = state.aiTotal {
                    let fivePt = String(format: "%.1f", Double(total) / 5.0)
                    Text("5 分制 \(fivePt)")
                        .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(brandGreen)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(brandGreen.opacity(0.11), in: Capsule())
                }
            }
            .frame(width: compact ? 96 : 114)

            // Center: 3-second tier & concise visual headline
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Image(systemName: "eye.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(brandGreen)
                    Text("3 秒基准档")
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .foregroundStyle(muted)
                    if let tier = state.firstImpression?.tier, !tier.isEmpty {
                        Text(XiaoyaTextSanitizer.clean(tier))
                            .font(.system(size: 10.5, weight: .bold, design: .rounded))
                            .foregroundStyle(brandGreen)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 1.5)
                            .background(brandGreen.opacity(0.12), in: Capsule())
                    }
                }

                let headline = state.firstImpression?.summary.isEmpty == false
                    ? state.firstImpression!.summary
                    : (state.overallComment.isEmpty ? (state.isScanning ? "正在校准格子边界并识别五维表现…" : "五维评分已生成") : state.overallComment)
                Text(XiaoyaTextSanitizer.clean(headline))
                    .font(.system(size: compact ? 12 : 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(ink)
                    .lineSpacing(2.5)
                    .lineLimit(4)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            // Right: 5-axis dynamic radar chart
            HandwritingRadarChart(
                dimensions: state.dimensions,
                brandGreen: brandGreen,
                ink: ink
            )
            .frame(width: compact ? 128 : 148, height: compact ? 114 : 132)
        }
        .padding(compact ? 11 : 14)
        .background(Color.white, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .stroke(brandGreen.opacity(0.18), lineWidth: 1)
        )
    }
}

private struct HandwritingRadarChart: View {
    let dimensions: [ChineseAIGradingDimensionState]
    let brandGreen: Color
    let ink: Color

    var body: some View {
        let count = max(dimensions.count, 5)
        let values: [Double] = dimensions.map { dim in
            guard let s = dim.score else { return 0.22 }
            return Double(max(1, min(5, s))) / 5.0
        }

        GeometryReader { geo in
            let center = CGPoint(x: geo.size.width / 2, y: geo.size.height / 2 + 2)
            let radius = min(geo.size.width, geo.size.height) * 0.34

            ZStack {
                Canvas { context, _ in
                    // Concentric pentagons (levels 1..5)
                    for ring in [0.4, 0.7, 1.0] {
                        var ringPath = Path()
                        for i in 0..<count {
                            let pt = point(index: i, total: count, center: center, radius: radius * ring)
                            if i == 0 { ringPath.move(to: pt) } else { ringPath.addLine(to: pt) }
                        }
                        ringPath.closeSubpath()
                        context.stroke(ringPath, with: .color(ink.opacity(0.1)), lineWidth: 0.9)
                    }

                    // Spokes
                    for i in 0..<count {
                        var spoke = Path()
                        spoke.move(to: center)
                        spoke.addLine(to: point(index: i, total: count, center: center, radius: radius))
                        context.stroke(spoke, with: .color(ink.opacity(0.08)), lineWidth: 0.8)
                    }

                    // Data polygon
                    if values.count == count {
                        var dataPath = Path()
                        for i in 0..<count {
                            let pt = point(index: i, total: count, center: center, radius: radius * values[i])
                            if i == 0 { dataPath.move(to: pt) } else { dataPath.addLine(to: pt) }
                        }
                        dataPath.closeSubpath()
                        context.fill(dataPath, with: .color(brandGreen.opacity(0.22)))
                        context.stroke(dataPath, with: .color(brandGreen), lineWidth: 1.8)

                        // Vertex dots (amber for <= 3, green for 4..5)
                        for i in 0..<count {
                            let pt = point(index: i, total: count, center: center, radius: radius * values[i])
                            let score = dimensions[i].score
                            let dotColor: Color = (score != nil && (score ?? 5) <= 3) ? Color.orange : brandGreen
                            let dot = CGRect(x: pt.x - 3.2, y: pt.y - 3.2, width: 6.4, height: 6.4)
                            context.fill(Path(ellipseIn: dot), with: .color(dotColor))
                        }
                    }
                }

                // Axis labels around vertices
                ForEach(Array(dimensions.enumerated()), id: \.offset) { idx, dim in
                    let labelPt = point(index: idx, total: count, center: center, radius: radius + 16)
                    let isWeak = (dim.score ?? 5) <= 3
                    Text(dim.label)
                        .font(.system(size: 10, weight: .bold, design: .rounded))
                        .foregroundStyle(isWeak ? Color.orange : ink.opacity(0.72))
                        .position(labelPt)
                }
            }
        }
    }

    private func point(index: Int, total: Int, center: CGPoint, radius: CGFloat) -> CGPoint {
        let angle = -Double.pi / 2 + (2 * Double.pi * Double(index)) / Double(total)
        return CGPoint(
            x: center.x + CGFloat(cos(angle)) * radius,
            y: center.y + CGFloat(sin(angle)) * radius
        )
    }
}

// MARK: - Widget 2: 5-Dimension Iconographic Diagnosis Matrix

private struct HandwritingDimensionMatrixWidget: View {
    let dimensions: [ChineseAIGradingDimensionState]
    let isScanning: Bool
    let brandGreen: Color
    let ink: Color
    let muted: Color
    var isWide: Bool = false
    @Binding var selectedDimKey: String?
    @State private var showAllComments: Bool = false

    private var displayedDetails: [ChineseAIGradingDimensionState] {
        let withComments = dimensions.filter { !$0.comment.isEmpty }
        guard !withComments.isEmpty else { return [] }
        if showAllComments { return withComments }
        if let selected = selectedDimKey, let hit = withComments.first(where: { $0.key == selected }) {
            return [hit]
        }
        // Default: show ALL deducted dimensions (< 5) so no deduction is hidden!
        let deducted = withComments.filter { ($0.score ?? 5) < 5 }
        return deducted.isEmpty ? Array(withComments.prefix(1)) : deducted
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Label("五维专项诊断", systemImage: "square.grid.3x2.fill")
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .foregroundStyle(ink)
                Spacer()
                if dimensions.contains(where: { !$0.comment.isEmpty }) {
                    Button {
                        withAnimation(.easeInOut(duration: 0.18)) {
                            selectedDimKey = nil
                            showAllComments.toggle()
                        }
                    } label: {
                        Text(showAllComments ? "仅看扣分项" : "展开全部 5 项")
                            .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                            .foregroundStyle(brandGreen)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 2.5)
                            .background(brandGreen.opacity(0.09), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .xiaoyaPointerHover()
                }
            }

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 7), count: 5), spacing: 7) {
                ForEach(dimensions) { dim in
                    let isWeak = (dim.score ?? 5) <= 3
                    let accent: Color = dim.score == nil ? muted : (isWeak ? Color.orange : brandGreen)
                    let isSelected = selectedDimKey == dim.key

                    Button {
                        withAnimation(.easeInOut(duration: 0.18)) {
                            showAllComments = false
                            selectedDimKey = isSelected ? nil : dim.key
                        }
                    } label: {
                        VStack(spacing: 4) {
                            HStack(spacing: 4) {
                                Image(systemName: iconFor(dim.key))
                                    .font(.system(size: 10.5, weight: .semibold))
                                    .foregroundStyle(accent)
                                Text(dim.label)
                                    .font(.system(size: 11.5, weight: .bold, design: .rounded))
                                    .foregroundStyle(ink)
                            }

                            if let score = dim.score {
                                Text("\(score)/5")
                                    .font(.system(size: 14.5, weight: .heavy, design: .monospaced))
                                    .foregroundStyle(accent)
                            } else {
                                Text(isScanning ? "…" : "—")
                                    .font(.system(size: 13.5, weight: .bold, design: .monospaced))
                                    .foregroundStyle(muted)
                            }

                            HStack(spacing: 2) {
                                ForEach(1...5, id: \.self) { step in
                                    Capsule()
                                        .fill(dim.score != nil && step <= (dim.score ?? 0) ? accent : ink.opacity(0.08))
                                        .frame(height: 3)
                                }
                            }

                            let chip = !dim.tag.isEmpty ? dim.tag : (dim.score == nil ? (isScanning ? "核查中" : "待评") : (isWeak ? "待加强" : "达标"))
                            Text(XiaoyaTextSanitizer.clean(chip))
                                .font(.system(size: 9.5, weight: .bold, design: .rounded))
                                .foregroundStyle(accent)
                                .lineLimit(1)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1.5)
                                .background(accent.opacity(0.1), in: Capsule())
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 7)
                        .frame(maxWidth: .infinity)
                        .background(Color.white, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .stroke(isSelected ? accent : accent.opacity(dim.score != nil ? 0.22 : 0.08), lineWidth: isSelected ? 1.8 : 1)
                        )
                    }
                    .buttonStyle(.plain)
                    .xiaoyaPointerHover()
                }
            }

            if !displayedDetails.isEmpty {
                let columns = isWide && displayedDetails.count >= 2
                    ? [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)]
                    : [GridItem(.flexible())]
                LazyVGrid(columns: columns, spacing: 7) {
                    ForEach(displayedDetails) { item in
                        let isWeak = (item.score ?? 5) <= 3
                        let accent: Color = isWeak ? Color.orange : brandGreen
                        HStack(alignment: .top, spacing: 7) {
                            Image(systemName: iconFor(item.key))
                                .font(.system(size: 11.5, weight: .bold))
                                .foregroundStyle(accent)
                                .padding(.top, 2)
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(spacing: 6) {
                                    Text("\(item.label)（\(item.score ?? 0)/5）")
                                        .font(.system(size: 11, weight: .bold, design: .rounded))
                                        .foregroundStyle(accent)
                                    if !item.mantra.isEmpty {
                                        Text(item.mantra)
                                            .font(.system(size: 10, weight: .medium, design: .rounded))
                                            .foregroundStyle(muted)
                                            .lineLimit(1)
                                    }
                                }
                                if let checks = item.checks, checks.count == item.checkTitles.count {
                                    HStack(spacing: 5) {
                                        ForEach(0..<checks.count, id: \.self) { idx in
                                            let ok = checks[idx]
                                            HStack(spacing: 2.5) {
                                                Image(systemName: ok ? "checkmark.circle.fill" : "xmark.circle.fill")
                                                    .font(.system(size: 9.5, weight: .bold))
                                                    .foregroundStyle(ok ? brandGreen : Color.orange)
                                                Text(item.checkTitles[idx])
                                                    .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                                                    .foregroundStyle(ok ? ink.opacity(0.75) : Color.orange)
                                                    .lineLimit(1)
                                            }
                                            .padding(.horizontal, 5)
                                            .padding(.vertical, 2)
                                            .background((ok ? brandGreen : Color.orange).opacity(0.08), in: Capsule())
                                        }
                                    }
                                }
                                Text(XiaoyaTextSanitizer.clean(item.comment))
                                    .font(.system(size: 11.5, weight: .medium, design: .rounded))
                                    .foregroundStyle(ink.opacity(0.86))
                                    .lineSpacing(2)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(9)
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                        .background(Color.white, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(accent.opacity(0.2), lineWidth: 1))
                    }
                }
            }
        }
        .padding(11)
        .background(Color.white.opacity(0.62), in: RoundedRectangle(cornerRadius: 15, style: .continuous))
    }

    private func iconFor(_ key: String) -> String {
        switch key {
        case "grid": return "square.grid.2x2"
        case "spacing": return "arrow.left.and.right"
        case "structure": return "rectangle.split.2x1"
        case "mainStroke": return "scribble.variable"
        case "neatness": return "sparkles"
        default: return "checkmark.circle"
        }
    }
}

// MARK: - Widget 3: Tianzige Geometric Guide Widget for Tomorrow's Fix Char

private struct HandwritingTianzigeFixWidget: View {
    let fix: HandwritingFixChar
    let brandGreen: Color
    let ink: Color
    let muted: Color
    let onSelectPin: () -> Void

    private var guideType: String {
        if let g = fix.guideType, !g.isEmpty { return g }
        switch fix.issueDimension {
        case .grid: return "bottom_baseline"
        case .spacing: return "box_margin"
        case .structure: return "left_third"
        case .mainStroke: return "stretch_stroke"
        case .neatness: return "box_margin"
        }
    }

    private var guideLegend: String {
        switch guideType {
        case "left_third": return "左收窄 1/3 虚线内"
        case "top_bottom": return "上紧下松 · 居中"
        case "bottom_baseline": return "上留空 · 下贴底线"
        case "center_axis": return "重心压正中竖线"
        case "stretch_stroke": return "主笔拉长舒展"
        default: return "居中占格 2/3"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Label("明日攻克单字（田字格图解）", systemImage: "target")
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .foregroundStyle(Color.orange)
                if let loc = fix.location, !loc.isEmpty {
                    Button(action: onSelectPin) {
                        HStack(spacing: 3) {
                            Image(systemName: "mappin.and.ellipse")
                                .font(.system(size: 10))
                            Text(XiaoyaTextSanitizer.clean(loc))
                                .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                        }
                        .foregroundStyle(muted)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(ink.opacity(0.06), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .xiaoyaPointerHover()
                }
                Spacer()
                Text("练 \(fix.practiceCount) 遍")
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .foregroundStyle(Color.orange)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2.5)
                    .background(Color.orange.opacity(0.12), in: Capsule())
            }

            HStack(alignment: .top, spacing: 14) {
                // Vector HanziStructureEngine diagram (with fallback to TianzigeGuideCanvas for rare chars)
                let firstChar = String(fix.char.prefix(1))
                let vectorGlyph: HanziRenderedGlyph? = HanziStrokeDatabase.shared.getCharData(firstChar).map(HanziRenderedGlyph.init)
                let vectorAnalysis: HanziStructureAnalysis? = vectorGlyph.map(HanziVisualEngine.analyze)

                VStack(spacing: 5) {
                    if let glyph = vectorGlyph, let analysis = vectorAnalysis {
                        HanziVisualDiagramView(
                            glyph: glyph,
                            gridKind: .mi,
                            mode: .structure(
                                analysis: analysis,
                                showRegions: true,
                                showGuides: true,
                                highlightMainStroke: fix.issueDimension == .mainStroke || guideType == "stretch_stroke"
                            )
                        )
                        .frame(width: 102, height: 102)
                        let badgeText = analysis.ratioBadges.first ?? (analysis.structureLabel.isEmpty ? guideLegend : analysis.structureLabel)
                        Text(XiaoyaTextSanitizer.clean(badgeText))
                            .font(.system(size: 9.5, weight: .bold, design: .rounded))
                            .foregroundStyle(Color.orange)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .frame(width: 108)
                    } else {
                        TianzigeGuideCanvas(char: fix.char, guideType: guideType, brandGreen: brandGreen, ink: ink)
                            .frame(width: 96, height: 96)
                        Text(guideLegend)
                            .font(.system(size: 9.5, weight: .bold, design: .rounded))
                            .foregroundStyle(Color.orange)
                            .lineLimit(1)
                            .minimumScaleFactor(0.82)
                            .frame(width: 104)
                    }
                }

                VStack(alignment: .leading, spacing: 7) {
                    if let prob = fix.currentProblem, !prob.isEmpty {
                        HStack(alignment: .top, spacing: 6) {
                            Image(systemName: "exclamationmark.circle.fill")
                                .font(.system(size: 12))
                                .foregroundStyle(Color.orange)
                                .padding(.top, 1)
                            VStack(alignment: .leading, spacing: 1) {
                                Text("现在的问题")
                                    .font(.system(size: 10.5, weight: .bold, design: .rounded))
                                    .foregroundStyle(muted)
                                Text(XiaoyaTextSanitizer.clean(prob))
                                    .font(.system(size: 12, weight: .medium, design: .rounded))
                                    .foregroundStyle(ink.opacity(0.86))
                            }
                        }
                    }

                    HStack(alignment: .top, spacing: 6) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(brandGreen)
                            .padding(.top, 1)
                        VStack(alignment: .leading, spacing: 1) {
                            Text("改成这样就得分")
                                .font(.system(size: 10.5, weight: .bold, design: .rounded))
                                .foregroundStyle(brandGreen)
                            Text(XiaoyaTextSanitizer.clean(fix.howToFix))
                                .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                                .foregroundStyle(ink)
                                .lineSpacing(2)
                        }
                    }

                    if !fix.tomorrowRule.isEmpty {
                        HStack(spacing: 6) {
                            Image(systemName: "flag.fill")
                                .font(.system(size: 11))
                                .foregroundStyle(brandGreen)
                            Text("明天只改这一条：\(XiaoyaTextSanitizer.clean(fix.tomorrowRule))")
                                .font(.system(size: 11.5, weight: .bold, design: .rounded))
                                .foregroundStyle(brandGreen)
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(brandGreen.opacity(0.09), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                }
            }
        }
        .padding(13)
        .background(Color.white, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Color.orange.opacity(0.28), lineWidth: 1.2)
        )
    }
}

private struct TianzigeGuideCanvas: View {
    let char: String
    let guideType: String
    let brandGreen: Color
    let ink: Color

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color(red: 0.995, green: 0.99, blue: 0.975))

            Canvas { context, size in
                let rect = CGRect(origin: .zero, size: size).insetBy(dx: 4, dy: 4)

                // Outer Tianzige border
                context.stroke(
                    Path(roundedRect: rect, cornerRadius: 6),
                    with: .color(ink.opacity(0.28)),
                    lineWidth: 1.2
                )

                // Inner dashed crosshairs
                let dash = StrokeStyle(lineWidth: 0.8, dash: [3, 3])
                var cross = Path()
                cross.move(to: CGPoint(x: rect.midX, y: rect.minY))
                cross.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
                cross.move(to: CGPoint(x: rect.minX, y: rect.midY))
                cross.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
                context.stroke(cross, with: .color(ink.opacity(0.15)), style: dash)

                // Geometric visual guide overlay tailored to AI's `guideType`
                switch guideType {
                case "left_third":
                    let thirdX = rect.minX + rect.width / 3.0
                    let leftZone = CGRect(x: rect.minX, y: rect.minY, width: rect.width / 3.0, height: rect.height)
                    context.fill(Path(leftZone), with: .color(Color.orange.opacity(0.12)))
                    var line = Path()
                    line.move(to: CGPoint(x: thirdX, y: rect.minY))
                    line.addLine(to: CGPoint(x: thirdX, y: rect.maxY))
                    context.stroke(line, with: .color(Color.orange), style: StrokeStyle(lineWidth: 1.6, dash: [4, 2]))

                case "top_bottom":
                    let splitY = rect.minY + rect.height * 0.42
                    let topZone = CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height * 0.42)
                    context.fill(Path(topZone), with: .color(brandGreen.opacity(0.1)))
                    var line = Path()
                    line.move(to: CGPoint(x: rect.minX, y: splitY))
                    line.addLine(to: CGPoint(x: rect.maxX, y: splitY))
                    context.stroke(line, with: .color(Color.orange), style: StrokeStyle(lineWidth: 1.6, dash: [4, 2]))

                case "bottom_baseline":
                    let baseY = rect.maxY - rect.height * 0.1
                    var baseLine = Path()
                    baseLine.move(to: CGPoint(x: rect.minX + 4, y: baseY))
                    baseLine.addLine(to: CGPoint(x: rect.maxX - 4, y: baseY))
                    context.stroke(baseLine, with: .color(Color.orange), lineWidth: 2.0)
                    let topBreath = CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height * 0.16)
                    context.fill(Path(topBreath), with: .color(brandGreen.opacity(0.1)))

                case "center_axis":
                    var axis = Path()
                    axis.move(to: CGPoint(x: rect.midX, y: rect.minY + 2))
                    axis.addLine(to: CGPoint(x: rect.midX, y: rect.maxY - 2))
                    context.stroke(axis, with: .color(Color.orange), lineWidth: 1.8)

                case "stretch_stroke":
                    let y = rect.midY + rect.height * 0.08
                    var arrow = Path()
                    arrow.move(to: CGPoint(x: rect.minX + 6, y: y))
                    arrow.addLine(to: CGPoint(x: rect.maxX - 6, y: y))
                    context.stroke(arrow, with: .color(Color.orange.opacity(0.85)), style: StrokeStyle(lineWidth: 2.0, lineCap: .round))

                default: // box_margin (2/3 safe inner box)
                    let inset = rect.width * 0.16
                    let safeBox = rect.insetBy(dx: inset, dy: inset)
                    context.stroke(
                        Path(roundedRect: safeBox, cornerRadius: 4),
                        with: .color(Color.orange.opacity(0.8)),
                        style: StrokeStyle(lineWidth: 1.5, dash: [4, 2])
                    )
                }
            }

            Text(char)
                .font(.system(size: 52, weight: .medium, design: .serif))
                .foregroundStyle(ink.opacity(0.88))
        }
    }
}

// MARK: - Widget 4: Mini Tianzige Best Chars + Parent Coach Card

private struct HandwritingBestCharsWidget: View {
    let bestChars: [ChineseStudyBestChar]
    let brandGreen: Color
    let ink: Color
    let muted: Color
    var stacked: Bool = false
    let onSelectPin: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Label("今日好字榜", systemImage: "star.fill")
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .foregroundStyle(brandGreen)
                Spacer()
                Text("点击单字可在左图高亮")
                    .font(.system(size: 10, weight: .medium, design: .rounded))
                    .foregroundStyle(muted)
            }

            if stacked {
                VStack(spacing: 7) {
                    ForEach(Array(bestChars.prefix(3).enumerated()), id: \.offset) { idx, best in
                        bestCharCard(idx: idx, best: best, horizontal: true)
                    }
                }
            } else {
                HStack(spacing: 8) {
                    ForEach(Array(bestChars.prefix(3).enumerated()), id: \.offset) { idx, best in
                        bestCharCard(idx: idx, best: best, horizontal: false)
                    }
                }
            }
        }
        .padding(11)
        .background(Color.white.opacity(0.62), in: RoundedRectangle(cornerRadius: 15, style: .continuous))
    }

    private func bestCharCard(idx: Int, best: ChineseStudyBestChar, horizontal: Bool) -> some View {
        Button {
            onSelectPin("best-\(idx)-\(best.char)")
        } label: {
            Group {
                if horizontal {
                    HStack(alignment: .center, spacing: 10) {
                        charTile(best.char)
                        VStack(alignment: .leading, spacing: 2.5) {
                            HStack(spacing: 6) {
                                Text(XiaoyaTextSanitizer.clean(best.tag))
                                    .font(.system(size: 10.5, weight: .bold, design: .rounded))
                                    .foregroundStyle(brandGreen)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 1.5)
                                    .background(brandGreen.opacity(0.11), in: Capsule())
                                if let loc = best.location, !loc.isEmpty {
                                    Text(XiaoyaTextSanitizer.clean(loc))
                                        .font(.system(size: 10, weight: .medium, design: .rounded))
                                        .foregroundStyle(muted)
                                        .lineLimit(1)
                                }
                            }
                            Text(XiaoyaTextSanitizer.clean(best.reason))
                                .font(.system(size: 11.5, weight: .medium, design: .rounded))
                                .foregroundStyle(ink.opacity(0.84))
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                        }
                        Spacer(minLength: 0)
                    }
                } else {
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(spacing: 7) {
                            charTile(best.char)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(XiaoyaTextSanitizer.clean(best.tag))
                                    .font(.system(size: 10, weight: .bold, design: .rounded))
                                    .foregroundStyle(brandGreen)
                                    .padding(.horizontal, 5.5)
                                    .padding(.vertical, 1.5)
                                    .background(brandGreen.opacity(0.11), in: Capsule())
                                if let loc = best.location, !loc.isEmpty {
                                    Text(XiaoyaTextSanitizer.clean(loc))
                                        .font(.system(size: 9.5, weight: .medium, design: .rounded))
                                        .foregroundStyle(muted)
                                        .lineLimit(1)
                                }
                            }
                        }
                        Text(XiaoyaTextSanitizer.clean(best.reason))
                            .font(.system(size: 11, weight: .medium, design: .rounded))
                            .foregroundStyle(ink.opacity(0.82))
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                    }
                }
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.white, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).stroke(brandGreen.opacity(0.18), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .xiaoyaPointerHover()
    }

    private func charTile(_ ch: String) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(brandGreen.opacity(0.08))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(brandGreen.opacity(0.32), lineWidth: 1)
                )
            Text(ch)
                .font(.system(size: 20, weight: .bold, design: .serif))
                .foregroundStyle(ink)
        }
        .frame(width: 34, height: 34)
    }
}

private struct HandwritingParentCoachWidget: View {
    let tip: String
    let brandGreen: Color
    let ink: Color

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "person.2.fill")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(brandGreen)
                .frame(width: 28, height: 28)
                .background(brandGreen.opacity(0.12), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            VStack(alignment: .leading, spacing: 4) {
                Text("给家长的沟通小贴士")
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .foregroundStyle(brandGreen)
                Text(XiaoyaTextSanitizer.clean(tip))
                    .font(.system(size: 12.5, weight: .medium, design: .rounded))
                    .foregroundStyle(ink)
                    .lineSpacing(3)
            }
            Spacer()
        }
        .padding(12)
        .background(brandGreen.opacity(0.06), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(brandGreen.opacity(0.2), lineWidth: 1))
    }
}

// MARK: - Dictation & Word Extraction Generative Boards

private struct DictationGenerativeBoardWidget: View {
    let state: ChineseAIGradingVisualState
    let brandGreen: Color
    let ink: Color
    let muted: Color
    let onSelectPin: (String) -> Void

    private var total: Int { state.gradedWords.count }
    private var wrongCount: Int { state.gradedWords.filter(\.isWrong).count }
    private var correctCount: Int { max(0, total - wrongCount) }
    private var ratio: Double { total > 0 ? Double(correctCount) / Double(total) : 0 }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Accuracy gauge header
            HStack(spacing: 16) {
                ZStack {
                    Circle().stroke(ink.opacity(0.08), lineWidth: 9)
                    Circle()
                        .trim(from: 0, to: total > 0 ? ratio : 0.1)
                        .stroke(brandGreen, style: StrokeStyle(lineWidth: 9, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(.spring(response: 0.5, dampingFraction: 0.8), value: ratio)
                    VStack(spacing: 0) {
                        Text(total > 0 ? "\(Int((ratio * 100).rounded()))%" : "…")
                            .font(.system(size: 20, weight: .heavy, design: .rounded))
                            .foregroundStyle(ink)
                        Text("正确率")
                            .font(.system(size: 9.5, weight: .bold, design: .rounded))
                            .foregroundStyle(muted)
                    }
                }
                .frame(width: 78, height: 78)

                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        metricChip("正确 \(correctCount)", tint: brandGreen)
                        metricChip("待订正 \(wrongCount)", tint: wrongCount > 0 ? Color.red.opacity(0.85) : muted)
                    }
                    Text(state.overallComment.isEmpty ? (state.isScanning ? "正在逐词定位并比对标准词语表…" : "点击错词可定位到纸面核对") : XiaoyaTextSanitizer.clean(state.overallComment))
                        .font(.system(size: 12.5, weight: .medium, design: .rounded))
                        .foregroundStyle(ink.opacity(0.86))
                        .lineSpacing(2.5)
                }
                Spacer()
            }
            .padding(13)
            .background(Color.white, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(brandGreen.opacity(0.18), lineWidth: 1))

            // Word card grid
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 155), spacing: 8)], spacing: 8) {
                ForEach(state.gradedWords) { item in
                    let isUnmatched = item.errorType == "unmatched"
                    let accent: Color = item.isWrong ? Color.red.opacity(0.85) : (isUnmatched ? Color.orange : brandGreen)
                    Button {
                        onSelectPin("word-\(item.text)")
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 6) {
                                Image(systemName: item.isWrong ? "xmark.circle.fill" : (isUnmatched ? "questionmark.circle.fill" : "checkmark.circle.fill"))
                                    .font(.system(size: 13))
                                    .foregroundStyle(accent)
                                Text(item.text)
                                    .font(.system(size: 14, weight: .bold, design: .rounded))
                                    .foregroundStyle(ink)
                                Spacer()
                                Text(errorBadge(item.errorType, isWrong: item.isWrong))
                                    .font(.system(size: 9.5, weight: .bold, design: .rounded))
                                    .foregroundStyle(accent)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(accent.opacity(0.11), in: Capsule())
                            }
                            if item.isWrong && !item.recognizedText.isEmpty {
                                Text("纸面：\(item.recognizedText)")
                                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                                    .foregroundStyle(Color.red.opacity(0.8))
                            }
                            if !item.reason.isEmpty {
                                Text(XiaoyaTextSanitizer.clean(item.reason))
                                    .font(.system(size: 11, weight: .medium, design: .rounded))
                                    .foregroundStyle(muted)
                                    .lineLimit(2)
                                    .multilineTextAlignment(.leading)
                            }
                        }
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.white, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(accent.opacity(item.isWrong || isUnmatched ? 0.28 : 0.14), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .xiaoyaPointerHover()
                }
            }
        }
    }

    private func metricChip(_ text: String, tint: Color) -> some View {
        Text(text)
            .font(.system(size: 11, weight: .bold, design: .rounded))
            .foregroundStyle(tint)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(tint.opacity(0.11), in: Capsule())
    }

    private func errorBadge(_ type: String, isWrong: Bool) -> String {
        switch type {
        case "missing": return "漏写"
        case "wrong_char": return "错别字"
        case "stroke_error": return "笔画误"
        case "homophone": return "同音字"
        case "unmatched": return "待核对"
        default: return isWrong ? "有误" : "正确"
        }
    }
}

private struct ExtractedWordsGenerativeWidget: View {
    let state: ChineseAIGradingVisualState
    let brandGreen: Color
    let ink: Color
    let muted: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("已识取生字词语", systemImage: "text.magnifyingglass")
                    .font(.system(size: 12.5, weight: .bold, design: .rounded))
                    .foregroundStyle(ink)
                Spacer()
                Text("\(state.extractedCandidates.count) 词")
                    .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(brandGreen)
            }
            if state.extractedCandidates.isEmpty {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small).tint(brandGreen)
                    Text(state.isScanning ? "正在从课本画面中提取重点词语…" : "未识别到明显词语")
                        .font(.system(size: 12, weight: .medium, design: .rounded))
                        .foregroundStyle(muted)
                }
                .padding(.vertical, 10)
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 95), spacing: 8)], spacing: 8) {
                    ForEach(state.extractedCandidates, id: \.text) { cand in
                        VStack(spacing: 2) {
                            Text(cand.text)
                                .font(.system(size: 14, weight: .bold, design: .rounded))
                                .foregroundStyle(ink)
                            if !cand.pinyin.isEmpty {
                                Text(cand.pinyin)
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundStyle(muted)
                            }
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 7)
                        .frame(maxWidth: .infinity)
                        .background(Color.white, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(brandGreen.opacity(0.22), lineWidth: 1))
                    }
                }
            }
        }
        .padding(13)
        .background(Color.white.opacity(0.7), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}
