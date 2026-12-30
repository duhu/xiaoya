import SwiftUI
import XiaoyaCore
import XiaoyaPlatform

/// Reusable right-hand Generative UI report canvas used by the standalone resizable Workbench window.
/// Built with generous desktop-grade typography (14–16pt body, 15pt headings, large vector diagrams)
/// so kids and parents can read effortlessly at arm's length without leaning in.
struct ChinesePhotoGradingRightCanvas: View {
    let state: ChineseAIGradingVisualState
    let brandGreen: Color
    let ink: Color
    let muted: Color
    @Binding var selectedDimKey: String?
    @Binding var highlightedPinId: String?
    @Binding var showRawReasoning: Bool
    var activeTomorrowGoal: ChineseStudyActiveTomorrowGoal? = nil
    var weeklyComparison: ChineseStudyWeeklyComparison? = nil
    var onSelectTomorrowGoal: ((ChineseStudyTomorrowGoalOption) -> Void)? = nil

    var body: some View {
        GeometryReader { geo in
            let isUltraWide = geo.size.width >= 920
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    switch state.mode {
                    case .scoreHandwriting:
                        if let prev = state.previousGoalCheck, !prev.goalTitle.isEmpty {
                            HandwritingPreviousGoalCheckBanner(
                                check: prev,
                                brandGreen: brandGreen,
                                ink: ink,
                                muted: muted
                            )
                        }

                        HandwritingScoreOverviewWidget(
                            state: state,
                            brandGreen: brandGreen,
                            ink: ink,
                            muted: muted
                        )

                        if let stats = state.pageStats, (stats.totalChars > 0 || !stats.summaryLine.isEmpty) {
                            HandwritingPageStatsStrip(
                                stats: stats,
                                brandGreen: brandGreen,
                                ink: ink,
                                muted: muted
                            )
                        }

                        HandwritingDimensionMatrixWidget(
                            dimensions: state.dimensions,
                            isScanning: state.isScanning,
                            brandGreen: brandGreen,
                            ink: ink,
                            muted: muted,
                            isUltraWide: isUltraWide,
                            selectedDimKey: $selectedDimKey
                        )

                        if !state.deductionAnnotations.isEmpty {
                            HandwritingDeductionListWidget(
                                annotations: state.deductionAnnotations,
                                highlightedPinId: $highlightedPinId,
                                brandGreen: brandGreen,
                                ink: ink,
                                muted: muted
                            )
                        }

                        if !state.nextFocusOneLiner.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            HandwritingNextFocusBanner(
                                text: state.nextFocusOneLiner,
                                brandGreen: brandGreen,
                                ink: ink
                            )
                        }

                        if isUltraWide {
                            HStack(alignment: .top, spacing: 16) {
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
                                VStack(alignment: .leading, spacing: 16) {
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

                        if !state.tomorrowGoalOptions.isEmpty {
                            HandwritingTomorrowGoalPickerWidget(
                                options: state.tomorrowGoalOptions,
                                selectedId: state.selectedTomorrowGoalId ?? activeTomorrowGoal?.id,
                                brandGreen: brandGreen,
                                ink: ink,
                                muted: muted,
                                onSelect: onSelectTomorrowGoal
                            )
                        }

                        if let weekly = weeklyComparison, weekly.isReadyForReview {
                            HandwritingWeeklyComparisonCard(
                                comparison: weekly,
                                brandGreen: brandGreen,
                                ink: ink,
                                muted: muted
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

                    case .gradeRecitation:
                        RecitationGenerativeBoardWidget(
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

                    // Raw reasoning disclosure lives discreetly at the bottom of the report
                    if !state.thinkingText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Button {
                                    withAnimation(.easeInOut(duration: 0.2)) { showRawReasoning.toggle() }
                                } label: {
                                    HStack(spacing: 6) {
                                        Image(systemName: "doc.text.magnifyingglass")
                                            .font(.system(size: 15, weight: .semibold))
                                        Text(showRawReasoning ? "收起原始分析" : "查看原始分析")
                                            .font(.system(size: 13, weight: .semibold, design: .rounded))
                                        Image(systemName: showRawReasoning ? "chevron.up" : "chevron.down")
                                            .font(.system(size: 13.5, weight: .bold))
                                    }
                                    .foregroundStyle(muted)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background(ink.opacity(0.06), in: Capsule())
                                }
                                .buttonStyle(.plain)
                                .xiaoyaPointerHover()
                                Spacer()
                            }

                            if showRawReasoning {
                                Text(XiaoyaTextSanitizer.clean(state.thinkingText))
                                    .font(.system(size: 13.5, weight: .regular, design: .rounded))
                                    .foregroundStyle(ink.opacity(0.8))
                                    .lineSpacing(5)
                                    .textSelection(.enabled)
                                    .padding(14)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(Color.white, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(ink.opacity(0.08), lineWidth: 1))
                            }
                        }
                        .padding(.top, 4)
                    }
                }
                .padding(.trailing, 6)
                .padding(.bottom, 12)
            }
        }
    }
}

/// Legacy overlay wrapper kept for reference compatibility.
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
        ChinesePhotoGradingRightCanvas(
            state: state,
            brandGreen: brandGreen,
            ink: ink,
            muted: muted,
            selectedDimKey: $selectedDimKey,
            highlightedPinId: $highlightedPinId,
            showRawReasoning: $showRawReasoning
        )
        .padding(16)
    }
}

// MARK: - Widget 1: Hero 25-pt Gauge + 3-Second Impression + Spacious 5-Axis Radar Chart

private struct HandwritingScoreOverviewWidget: View {
    let state: ChineseAIGradingVisualState
    let brandGreen: Color
    let ink: Color
    let muted: Color

    private var totalScore: Int { state.aiTotal ?? 0 }
    private var gaugeRatio: Double { min(1.0, max(0.0, Double(totalScore) / 25.0)) }

    var body: some View {
        HStack(spacing: 18) {
            // Left: Bold 25-pt circular gauge
            VStack(spacing: 8) {
                ZStack {
                    Circle()
                        .stroke(ink.opacity(0.08), lineWidth: 11)
                    Circle()
                        .trim(from: 0, to: state.aiTotal != nil ? gaugeRatio : (state.isScanning ? 0.14 : 0))
                        .stroke(
                            brandGreen,
                            style: StrokeStyle(lineWidth: 11, lineCap: .round)
                        )
                        .rotationEffect(.degrees(-90))
                        .animation(.spring(response: 0.6, dampingFraction: 0.78), value: totalScore)

                    VStack(spacing: 0) {
                        if let total = state.aiTotal {
                            Text("\(total)")
                                .font(.system(size: 34, weight: .heavy, design: .rounded))
                                .foregroundStyle(ink)
                                .contentTransition(.numericText())
                            Text("/ 25 分")
                                .font(.system(size: 15, weight: .bold, design: .rounded))
                                .foregroundStyle(muted)
                        } else {
                            Image(systemName: "viewfinder")
                                .font(.system(size: 24, weight: .semibold))
                                .foregroundStyle(brandGreen)
                            Text("扫描中")
                                .font(.system(size: 15, weight: .semibold, design: .rounded))
                                .foregroundStyle(muted)
                        }
                    }
                }
                .frame(width: 108, height: 108)

                if let total = state.aiTotal {
                    let fivePt = String(format: "%.1f", Double(total) / 5.0)
                    Text("5 分制 \(fivePt)")
                        .font(.system(size: 15, weight: .bold, design: .monospaced))
                        .foregroundStyle(brandGreen)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 3.5)
                        .background(brandGreen.opacity(0.11), in: Capsule())
                }
            }
            .frame(width: 124)

            // Center: 3-second tier, paper type badge & clear readable headline
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: "eye.fill")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(brandGreen)
                    Text("3 秒基准档")
                        .font(.system(size: 14, weight: .bold, design: .rounded))
                        .foregroundStyle(muted)
                    if let tier = state.firstImpression?.tier, !tier.isEmpty {
                        Text(XiaoyaTextSanitizer.clean(tier))
                            .font(.system(size: 13, weight: .bold, design: .rounded))
                            .foregroundStyle(brandGreen)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 3)
                            .background(brandGreen.opacity(0.13), in: Capsule())
                    }
                    if let paperLabel = paperTypeDisplayName(state.paperType) {
                        Text(paperLabel)
                            .font(.system(size: 15, weight: .bold, design: .rounded))
                            .foregroundStyle(ink.opacity(0.78))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(ink.opacity(0.07), in: Capsule())
                    }
                    if state.paperType == "tianzige" && !state.tianzigeAlignMode.isEmpty {
                        Text(tianzigeModeLabel(state.tianzigeAlignMode))
                            .font(.system(size: 14, weight: .semibold, design: .rounded))
                            .foregroundStyle(muted)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(ink.opacity(0.05), in: Capsule())
                    }
                }

                let headline = state.firstImpression?.summary.isEmpty == false
                    ? state.firstImpression!.summary
                    : (state.overallComment.isEmpty ? (state.isScanning ? "正在校准格子边界并识别五维表现…" : "五维评分已生成") : state.overallComment)
                Text(XiaoyaTextSanitizer.clean(headline))
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .foregroundStyle(ink)
                    .lineSpacing(4.5)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            // Right: Spacious 5-axis radar chart
            HandwritingRadarChart(
                dimensions: state.dimensions,
                brandGreen: brandGreen,
                ink: ink
            )
            .frame(width: 176, height: 158)
        }
        .padding(18)
        .background(Color.white, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(brandGreen.opacity(0.18), lineWidth: 1)
        )
    }

    private func paperTypeDisplayName(_ raw: String) -> String? {
        switch raw {
        case "lined": return "横线纸"
        case "tianzige": return "田字格"
        case "square": return "方格本"
        case "blank": return "空白纸"
        default: return nil
        }
    }

    private func tianzigeModeLabel(_ raw: String) -> String {
        switch raw {
        case "center", "centered": return "居中占格"
        case "bottom", "baseline": return "贴底对齐"
        case "mixed": return "对齐不统一"
        default: return raw
        }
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
                    for ring in [0.4, 0.7, 1.0] {
                        var ringPath = Path()
                        for i in 0..<count {
                            let pt = point(index: i, total: count, center: center, radius: radius * ring)
                            if i == 0 { ringPath.move(to: pt) } else { ringPath.addLine(to: pt) }
                        }
                        ringPath.closeSubpath()
                        context.stroke(ringPath, with: .color(ink.opacity(0.12)), lineWidth: 1.0)
                    }

                    for i in 0..<count {
                        var spoke = Path()
                        spoke.move(to: center)
                        spoke.addLine(to: point(index: i, total: count, center: center, radius: radius))
                        context.stroke(spoke, with: .color(ink.opacity(0.09)), lineWidth: 0.9)
                    }

                    if values.count == count {
                        var dataPath = Path()
                        for i in 0..<count {
                            let pt = point(index: i, total: count, center: center, radius: radius * values[i])
                            if i == 0 { dataPath.move(to: pt) } else { dataPath.addLine(to: pt) }
                        }
                        dataPath.closeSubpath()
                        context.fill(dataPath, with: .color(brandGreen.opacity(0.22)))
                        context.stroke(dataPath, with: .color(brandGreen), lineWidth: 2.0)

                        for i in 0..<count {
                            let pt = point(index: i, total: count, center: center, radius: radius * values[i])
                            let score = dimensions[i].score
                            let dotColor: Color = (score != nil && (score ?? 5) <= 3) ? Color.orange : brandGreen
                            let dot = CGRect(x: pt.x - 4, y: pt.y - 4, width: 8, height: 8)
                            context.fill(Path(ellipseIn: dot), with: .color(dotColor))
                        }
                    }
                }

                ForEach(Array(dimensions.enumerated()), id: \.offset) { idx, dim in
                    let labelPt = point(index: idx, total: count, center: center, radius: radius + 20)
                    let isWeak = (dim.score ?? 5) <= 3
                    Text(dim.label)
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                        .foregroundStyle(isWeak ? Color.orange : ink.opacity(0.78))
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

// MARK: - Widget 2: Spacious 5-Dimension Diagnosis Matrix + 2x2 Check Pills

private struct HandwritingDimensionMatrixWidget: View {
    let dimensions: [ChineseAIGradingDimensionState]
    let isScanning: Bool
    let brandGreen: Color
    let ink: Color
    let muted: Color
    var isUltraWide: Bool = false
    @Binding var selectedDimKey: String?
    @State private var showAllComments: Bool = false

    private var displayedDetails: [ChineseAIGradingDimensionState] {
        let withComments = dimensions.filter { !$0.comment.isEmpty }
        guard !withComments.isEmpty else { return [] }
        if showAllComments { return withComments }
        if let selected = selectedDimKey, let hit = withComments.first(where: { $0.key == selected }) {
            return [hit]
        }
        let deducted = withComments.filter { ($0.score ?? 5) < 5 }
        return deducted.isEmpty ? Array(withComments.prefix(1)) : deducted
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Label("五维专项诊断", systemImage: "square.grid.3x2.fill")
                    .font(.system(size: 15, weight: .bold, design: .rounded))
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
                            .font(.system(size: 15, weight: .semibold, design: .rounded))
                            .foregroundStyle(XiaoyaAccentContrast(brandGreen).onPaper)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(brandGreen.opacity(0.1), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .xiaoyaPointerHover()
                }
            }

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 9), count: 5), spacing: 9) {
                ForEach(dimensions) { dim in
                    let isWeak = (dim.score ?? 5) <= 3
                    let accent: Color = dim.score == nil ? muted : (isWeak ? Color.orange : brandGreen)
                    let foreground = dim.score == nil || isWeak ? accent : XiaoyaAccentContrast(brandGreen).onPaper
                    let isSelected = selectedDimKey == dim.key

                    Button {
                        withAnimation(.easeInOut(duration: 0.18)) {
                            showAllComments = false
                            selectedDimKey = isSelected ? nil : dim.key
                        }
                    } label: {
                        VStack(spacing: 6) {
                            HStack(spacing: 5) {
                                Image(systemName: iconFor(dim.key))
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(foreground)
                                Text(dim.label)
                                    .font(.system(size: 14, weight: .bold, design: .rounded))
                                    .foregroundStyle(ink)
                            }

                            if let score = dim.score {
                                Text("\(score)/5")
                                    .font(.system(size: 18, weight: .heavy, design: .monospaced))
                                    .foregroundStyle(foreground)
                            } else {
                                Text(isScanning ? "…" : "—")
                                    .font(.system(size: 17, weight: .bold, design: .monospaced))
                                    .foregroundStyle(muted)
                            }

                            HStack(spacing: 2.5) {
                                ForEach(1...5, id: \.self) { step in
                                    Capsule()
                                        .fill(dim.score != nil && step <= (dim.score ?? 0) ? accent : ink.opacity(0.09))
                                        .frame(height: 4)
                                }
                            }

                            let chip = !dim.tag.isEmpty ? dim.tag : (dim.score == nil ? (isScanning ? "核查中" : "待评") : (isWeak ? "待加强" : "达标"))
                            Text(XiaoyaTextSanitizer.clean(chip))
                                .font(.system(size: 14, weight: .bold, design: .rounded))
                                .foregroundStyle(foreground)
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2.5)
                                .background(accent.opacity(0.11), in: Capsule())
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 10)
                        .frame(maxWidth: .infinity)
                        .background(Color.white, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 13, style: .continuous)
                                .stroke(isSelected ? accent : accent.opacity(dim.score != nil ? 0.24 : 0.08), lineWidth: isSelected ? 2 : 1)
                        )
                    }
                    .buttonStyle(.plain)
                    .xiaoyaPointerHover()
                }
            }

            if !displayedDetails.isEmpty {
                let columns = isUltraWide && displayedDetails.count >= 2
                    ? [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]
                    : [GridItem(.flexible())]
                LazyVGrid(columns: columns, spacing: 10) {
                    ForEach(displayedDetails) { item in
                        let isWeak = (item.score ?? 5) <= 3
                        let accent: Color = isWeak ? Color.orange : brandGreen
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 8) {
                                Image(systemName: iconFor(item.key))
                                    .font(.system(size: 14, weight: .bold))
                                    .foregroundStyle(accent)
                                Text("\(item.label) · \(item.score ?? 0) / 5 分")
                                    .font(.system(size: 14, weight: .bold, design: .rounded))
                                    .foregroundStyle(accent)
                                Spacer()
                                if !item.mantra.isEmpty {
                                    Text(item.mantra)
                                        .font(.system(size: 15, weight: .medium, design: .rounded))
                                        .foregroundStyle(muted)
                                        .lineLimit(1)
                                }
                            }

                            if let checks = item.checks, checks.count == item.checkTitles.count {
                                LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 6) {
                                    ForEach(0..<checks.count, id: \.self) { idx in
                                        let ok = checks[idx]
                                        HStack(spacing: 5) {
                                            Image(systemName: ok ? "checkmark.circle.fill" : "xmark.circle.fill")
                                                .font(.system(size: 15, weight: .bold))
                                                .foregroundStyle(ok ? brandGreen : Color.orange)
                                            Text(item.checkTitles[idx])
                                                .font(.system(size: 15, weight: .semibold, design: .rounded))
                                                .foregroundStyle(ok ? ink.opacity(0.8) : Color.orange)
                                                .lineLimit(1)
                                            Spacer(minLength: 0)
                                        }
                                        .padding(.horizontal, 9)
                                        .padding(.vertical, 5)
                                        .background((ok ? brandGreen : Color.orange).opacity(0.08), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                    }
                                }
                            }

                            Text(XiaoyaTextSanitizer.clean(item.comment))
                                .font(.system(size: 14, weight: .medium, design: .rounded))
                                .foregroundStyle(ink.opacity(0.9))
                                .lineSpacing(4.5)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                        .background(Color.white, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).stroke(accent.opacity(0.22), lineWidth: 1))
                    }
                }
            }
        }
        .padding(15)
        .background(Color.white.opacity(0.65), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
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

// MARK: - Widget 3: Large Vector Hanzi Dissection Widget for Tomorrow's Fix Char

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
        let firstChar = String(fix.char.prefix(1))
        let vectorGlyph: HanziRenderedGlyph? = HanziGlyphRenderCache.shared.glyph(forChar: firstChar)
        let vectorAnalysis: HanziStructureAnalysis? = vectorGlyph.map { HanziGlyphRenderCache.shared.structureAnalysis(for: $0) }

        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Label("明日攻克单字", systemImage: "target")
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .foregroundStyle(Color.orange)
                if let loc = fix.location, !loc.isEmpty {
                    Button(action: onSelectPin) {
                        HStack(spacing: 4) {
                            Image(systemName: "mappin.and.ellipse")
                                .font(.system(size: 15))
                            Text(XiaoyaTextSanitizer.clean(loc))
                                .font(.system(size: 15, weight: .semibold, design: .rounded))
                        }
                        .foregroundStyle(ink.opacity(0.78))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 3.5)
                        .background(ink.opacity(0.06), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .xiaoyaPointerHover()
                }
                Spacer()
                Text("明天练 \(fix.practiceCount) 遍")
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .foregroundStyle(Color.orange)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Color.orange.opacity(0.12), in: Capsule())
            }

            HStack(alignment: .top, spacing: 18) {
                // Large crisp 136x136 vector Hanzi diagram
                VStack(spacing: 7) {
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
                        .frame(width: 136, height: 136)
                        let badgeText = analysis.ratioBadges.first ?? (analysis.structureLabel.isEmpty ? guideLegend : analysis.structureLabel)
                        Text(XiaoyaTextSanitizer.clean(badgeText))
                            .font(.system(size: 15, weight: .bold, design: .rounded))
                            .foregroundStyle(Color.orange)
                            .lineLimit(1)
                            .minimumScaleFactor(0.82)
                            .frame(width: 140)
                    } else {
                        TianzigeGuideCanvas(char: firstChar, guideType: guideType, brandGreen: brandGreen, ink: ink)
                            .frame(width: 132, height: 132)
                        Text(guideLegend)
                            .font(.system(size: 15, weight: .bold, design: .rounded))
                            .foregroundStyle(Color.orange)
                            .lineLimit(1)
                            .minimumScaleFactor(0.82)
                            .frame(width: 140)
                    }
                }

                VStack(alignment: .leading, spacing: 11) {
                    if let prob = fix.currentProblem, !prob.isEmpty {
                        VStack(alignment: .leading, spacing: 3) {
                            Label("现在的问题", systemImage: "exclamationmark.circle.fill")
                                .font(.system(size: 13, weight: .bold, design: .rounded))
                                .foregroundStyle(Color.orange)
                            Text(XiaoyaTextSanitizer.clean(prob))
                                .font(.system(size: 14.5, weight: .medium, design: .rounded))
                                .foregroundStyle(ink.opacity(0.88))
                                .lineSpacing(4)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }

                    VStack(alignment: .leading, spacing: 3) {
                        Label("改成这样就得分", systemImage: "checkmark.circle.fill")
                            .font(.system(size: 13, weight: .bold, design: .rounded))
                            .foregroundStyle(brandGreen)
                        Text(XiaoyaTextSanitizer.clean(fix.howToFix))
                            .font(.system(size: 15, weight: .semibold, design: .rounded))
                            .foregroundStyle(ink)
                            .lineSpacing(4.5)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            if !fix.tomorrowRule.isEmpty {
                HStack(spacing: 8) {
                    Image(systemName: "flag.fill")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(brandGreen)
                    Text("明天只改这一条：\(XiaoyaTextSanitizer.clean(fix.tomorrowRule))")
                        .font(.system(size: 14.5, weight: .bold, design: .rounded))
                        .foregroundStyle(brandGreen)
                        .lineSpacing(3)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(brandGreen.opacity(0.09), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            }
        }
        .padding(16)
        .background(Color.white, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Color.orange.opacity(0.3), lineWidth: 1.3)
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
                context.stroke(
                    Path(roundedRect: rect, cornerRadius: 6),
                    with: .color(ink.opacity(0.28)),
                    lineWidth: 1.3
                )
                let dash = StrokeStyle(lineWidth: 0.9, dash: [4, 3])
                var cross = Path()
                cross.move(to: CGPoint(x: rect.midX, y: rect.minY))
                cross.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
                cross.move(to: CGPoint(x: rect.minX, y: rect.midY))
                cross.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
                context.stroke(cross, with: .color(ink.opacity(0.15)), style: dash)

                switch guideType {
                case "left_third":
                    let thirdX = rect.minX + rect.width / 3.0
                    let leftZone = CGRect(x: rect.minX, y: rect.minY, width: rect.width / 3.0, height: rect.height)
                    context.fill(Path(leftZone), with: .color(Color.orange.opacity(0.12)))
                    var line = Path()
                    line.move(to: CGPoint(x: thirdX, y: rect.minY))
                    line.addLine(to: CGPoint(x: thirdX, y: rect.maxY))
                    context.stroke(line, with: .color(Color.orange), style: StrokeStyle(lineWidth: 1.8, dash: [4, 2]))
                case "top_bottom":
                    let splitY = rect.minY + rect.height * 0.42
                    context.fill(Path(CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height * 0.42)), with: .color(brandGreen.opacity(0.1)))
                    var line = Path()
                    line.move(to: CGPoint(x: rect.minX, y: splitY))
                    line.addLine(to: CGPoint(x: rect.maxX, y: splitY))
                    context.stroke(line, with: .color(Color.orange), style: StrokeStyle(lineWidth: 1.8, dash: [4, 2]))
                case "bottom_baseline":
                    let baseY = rect.maxY - rect.height * 0.1
                    var baseLine = Path()
                    baseLine.move(to: CGPoint(x: rect.minX + 4, y: baseY))
                    baseLine.addLine(to: CGPoint(x: rect.maxX - 4, y: baseY))
                    context.stroke(baseLine, with: .color(Color.orange), lineWidth: 2.2)
                case "center_axis":
                    var axis = Path()
                    axis.move(to: CGPoint(x: rect.midX, y: rect.minY + 2))
                    axis.addLine(to: CGPoint(x: rect.midX, y: rect.maxY - 2))
                    context.stroke(axis, with: .color(Color.orange), lineWidth: 2.0)
                case "stretch_stroke":
                    let y = rect.midY + rect.height * 0.08
                    var arrow = Path()
                    arrow.move(to: CGPoint(x: rect.minX + 6, y: y))
                    arrow.addLine(to: CGPoint(x: rect.maxX - 6, y: y))
                    context.stroke(arrow, with: .color(Color.orange.opacity(0.85)), style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
                default:
                    let inset = rect.width * 0.16
                    context.stroke(
                        Path(roundedRect: rect.insetBy(dx: inset, dy: inset), cornerRadius: 4),
                        with: .color(Color.orange.opacity(0.8)),
                        style: StrokeStyle(lineWidth: 1.6, dash: [4, 2])
                    )
                }
            }

            Text(String(char.prefix(1)))
                .font(.system(size: 72, weight: .medium, design: .serif))
                .foregroundStyle(ink.opacity(0.88))
        }
    }
}

// MARK: - Widget 4: Large Readable Best Chars + Parent Coach Card

private struct HandwritingBestCharsWidget: View {
    let bestChars: [ChineseStudyBestChar]
    let brandGreen: Color
    let ink: Color
    let muted: Color
    var stacked: Bool = true
    let onSelectPin: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack {
                Label("今日好字榜", systemImage: "star.fill")
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .foregroundStyle(brandGreen)
                Spacer()
                Text("点击单字在左图定位")
                    .font(.system(size: 15, weight: .medium, design: .rounded))
                    .foregroundStyle(muted)
            }

            VStack(spacing: 10) {
                ForEach(Array(bestChars.prefix(3).enumerated()), id: \.offset) { idx, best in
                    Button {
                        onSelectPin("best-\(idx)-\(best.char)")
                    } label: {
                        HStack(alignment: .center, spacing: 14) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 11, style: .continuous)
                                    .fill(brandGreen.opacity(0.09))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                                            .stroke(brandGreen.opacity(0.35), lineWidth: 1.2)
                                    )
                                Text(best.char)
                                    .font(.system(size: 28, weight: .bold, design: .serif))
                                    .foregroundStyle(ink)
                            }
                            .frame(width: 48, height: 48)

                            VStack(alignment: .leading, spacing: 4) {
                                HStack(spacing: 8) {
                                    Text(XiaoyaTextSanitizer.clean(best.tag))
                                        .font(.system(size: 15, weight: .bold, design: .rounded))
                                        .foregroundStyle(XiaoyaAccentContrast(brandGreen).onPaper)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 2.5)
                                        .background(brandGreen.opacity(0.11), in: Capsule())
                                    if let loc = best.location, !loc.isEmpty {
                                        Text(XiaoyaTextSanitizer.clean(loc))
                                            .font(.system(size: 15, weight: .medium, design: .rounded))
                                            .foregroundStyle(muted)
                                            .lineLimit(1)
                                    }
                                }
                                Text(XiaoyaTextSanitizer.clean(best.reason))
                                    .font(.system(size: 14, weight: .medium, design: .rounded))
                                    .foregroundStyle(ink.opacity(0.88))
                                    .lineSpacing(3.5)
                                    .multilineTextAlignment(.leading)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.white, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).stroke(brandGreen.opacity(0.18), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .xiaoyaPointerHover()
                }
            }
        }
        .padding(15)
        .background(Color.white.opacity(0.65), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

private struct HandwritingParentCoachWidget: View {
    let tip: String
    let brandGreen: Color
    let ink: Color

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "person.2.fill")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(brandGreen)
                .frame(width: 28, height: 28)
                .background(brandGreen.opacity(0.12), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            VStack(alignment: .leading, spacing: 6) {
                Text("给家长的沟通小贴士")
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .foregroundStyle(brandGreen)
                Text(XiaoyaTextSanitizer.clean(tip))
                    .font(.system(size: 14.5, weight: .medium, design: .rounded))
                    .foregroundStyle(ink.opacity(0.92))
                    .lineSpacing(5)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
        }
        .padding(16)
        .background(brandGreen.opacity(0.07), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(brandGreen.opacity(0.22), lineWidth: 1))
    }
}

// MARK: - v3 Widgets: Previous Goal Check, Page Stats, Deduction Red-Box List, Next Focus, Tomorrow Goal Picker, 1-Week Review

private struct HandwritingPreviousGoalCheckBanner: View {
    let check: ChineseStudyPreviousGoalCheck
    let brandGreen: Color
    let ink: Color
    let muted: Color

    var body: some View {
        let accent = check.achieved ? brandGreen : Color.orange
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: check.achieved ? "checkmark.seal.fill" : "flag.badge.ellipsis")
                .font(.system(size: 14.5, weight: .bold))
                .foregroundStyle(accent)
                .frame(width: 28, height: 28)
                .background(accent.opacity(0.13), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 8) {
                    Text("昨日目标验收")
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                        .foregroundStyle(muted)
                    Text(check.achieved ? "已达标" : "继续加油")
                        .font(.system(size: 13.5, weight: .bold, design: .rounded))
                        .foregroundStyle(accent)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2.5)
                        .background(accent.opacity(0.13), in: Capsule())
                }
                Text(XiaoyaTextSanitizer.clean(check.goalTitle))
                    .font(.system(size: 16, weight: .bold, design: .rounded))
                    .foregroundStyle(ink)
                if !check.comment.isEmpty {
                    Text(XiaoyaTextSanitizer.clean(check.comment))
                        .font(.system(size: 14.5, weight: .medium, design: .rounded))
                        .foregroundStyle(ink.opacity(0.86))
                        .lineSpacing(4)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .background(accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 15, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).stroke(accent.opacity(0.26), lineWidth: 1))
    }
}

private struct HandwritingPageStatsStrip: View {
    let stats: ChineseStudyPageStats
    let brandGreen: Color
    let ink: Color
    let muted: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Label("整页量化统计", systemImage: "number.square.fill")
                    .font(.system(size: 16, weight: .bold, design: .rounded))
                    .foregroundStyle(ink)
                if stats.totalChars > 0 {
                    Text("共 \(stats.totalChars) 字")
                        .font(.system(size: 14, weight: .bold, design: .monospaced))
                        .foregroundStyle(brandGreen)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 3)
                        .background(brandGreen.opacity(0.11), in: Capsule())
                }
                Spacer()
            }

            HStack(spacing: 8) {
                statPill("占格", count: stats.gridIssueCount)
                statPill("结构", count: stats.structureIssueCount)
                statPill("主笔", count: stats.mainStrokeIssueCount)
                statPill("涂改", count: stats.neatnessIssueCount)
            }

            if !stats.summaryLine.isEmpty {
                Text(XiaoyaTextSanitizer.clean(stats.summaryLine))
                    .font(.system(size: 14.5, weight: .medium, design: .rounded))
                    .foregroundStyle(ink.opacity(0.86))
                    .lineSpacing(4)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(14)
        .background(Color.white, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).stroke(ink.opacity(0.08), lineWidth: 1))
    }

    private func statPill(_ title: String, count: Int) -> some View {
        let hasIssue = count > 0
        let tint: Color = hasIssue ? Color.orange : brandGreen
        return HStack(spacing: 5) {
            Text(title)
                .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                .foregroundStyle(muted)
            Text(hasIssue ? "\(count) 处" : "0 处")
                .font(.system(size: 14.5, weight: .bold, design: .monospaced))
                .foregroundStyle(tint)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity)
        .background(tint.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

private struct HandwritingDeductionListWidget: View {
    let annotations: [ChineseStudyDeductionAnnotation]
    @Binding var highlightedPinId: String?
    let brandGreen: Color
    let ink: Color
    let muted: Color

    private let redAccent = Color(red: 0.88, green: 0.22, blue: 0.20)

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack {
                Label("纸面扣分标注（\(annotations.count) 处）", systemImage: "exclamationmark.square.fill")
                    .font(.system(size: 16, weight: .bold, design: .rounded))
                    .foregroundStyle(redAccent)
                Spacer()
                Text("点击编号与左图红框联动")
                    .font(.system(size: 13.5, weight: .medium, design: .rounded))
                    .foregroundStyle(muted)
            }

            VStack(spacing: 8) {
                ForEach(annotations) { ann in
                    let isSelected = highlightedPinId == ann.id
                    Button {
                        withAnimation(.easeInOut(duration: 0.16)) {
                            highlightedPinId = isSelected ? nil : ann.id
                        }
                    } label: {
                        HStack(alignment: .top, spacing: 11) {
                            Text(ChinesePhotoCalloutPin.circledNumber(ann.index))
                                .font(.system(size: 14.5, weight: .heavy, design: .rounded))
                                .foregroundStyle(.white)
                                .frame(width: 28, height: 28)
                                .background(redAccent.opacity(isSelected ? 1.0 : 0.88), in: Circle())

                            VStack(alignment: .leading, spacing: 4) {
                                HStack(spacing: 7) {
                                    if !ann.label.isEmpty {
                                        Text(XiaoyaTextSanitizer.clean(ann.label))
                                            .font(.system(size: 15.5, weight: .bold, design: .rounded))
                                            .foregroundStyle(ink)
                                    }
                                    Text(dimensionName(ann.dimension))
                                        .font(.system(size: 13.5, weight: .bold, design: .rounded))
                                        .foregroundStyle(redAccent)
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 2)
                                        .background(redAccent.opacity(0.11), in: Capsule())
                                    if ann.deduct > 0 {
                                        Text("-\(ann.deduct) 分")
                                            .font(.system(size: 13.5, weight: .bold, design: .monospaced))
                                            .foregroundStyle(redAccent)
                                    }
                                    if let loc = ann.location, !loc.isEmpty {
                                        Text(XiaoyaTextSanitizer.clean(loc))
                                            .font(.system(size: 13.5, weight: .medium, design: .rounded))
                                            .foregroundStyle(muted)
                                            .lineLimit(1)
                                    }
                                }
                                if !ann.note.isEmpty {
                                    Text(XiaoyaTextSanitizer.clean(ann.note))
                                        .font(.system(size: 14.5, weight: .medium, design: .rounded))
                                        .foregroundStyle(ink.opacity(0.88))
                                        .lineSpacing(4)
                                        .multilineTextAlignment(.leading)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(11)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(isSelected ? redAccent.opacity(0.08) : Color.white, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .stroke(isSelected ? redAccent : redAccent.opacity(0.18), lineWidth: isSelected ? 1.8 : 1)
                        )
                    }
                    .buttonStyle(.plain)
                    .xiaoyaPointerHover()
                }
            }
        }
        .padding(15)
        .background(Color.white.opacity(0.70), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func dimensionName(_ raw: String) -> String {
        switch raw {
        case "grid": return "占格"
        case "spacing": return "字距"
        case "structure": return "结构"
        case "mainStroke", "main_stroke": return "主笔"
        case "neatness": return "涂改"
        default: return raw
        }
    }
}

private struct HandwritingNextFocusBanner: View {
    let text: String
    let brandGreen: Color
    let ink: Color

    var body: some View {
        HStack(spacing: 11) {
            Image(systemName: "scope")
                .font(.system(size: 14.5, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 28, height: 28)
                .background(brandGreen, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text("下次只改这一个")
                    .font(.system(size: 13.5, weight: .bold, design: .rounded))
                    .foregroundStyle(brandGreen)
                Text(XiaoyaTextSanitizer.clean(text))
                    .font(.system(size: 16, weight: .bold, design: .rounded))
                    .foregroundStyle(ink)
                    .lineSpacing(4)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .background(brandGreen.opacity(0.10), in: RoundedRectangle(cornerRadius: 15, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).stroke(brandGreen.opacity(0.32), lineWidth: 1.2))
    }
}

private struct HandwritingTomorrowGoalPickerWidget: View {
    let options: [ChineseStudyTomorrowGoalOption]
    let selectedId: String?
    let brandGreen: Color
    let ink: Color
    let muted: Color
    let onSelect: ((ChineseStudyTomorrowGoalOption) -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack {
                Label("明天小目标（选 1 条）", systemImage: "flag.checkered")
                    .font(.system(size: 16, weight: .bold, design: .rounded))
                    .foregroundStyle(ink)
                Spacer()
                Text("选定后下次打分自动验收")
                    .font(.system(size: 13.5, weight: .medium, design: .rounded))
                    .foregroundStyle(muted)
            }

            VStack(spacing: 9) {
                ForEach(options.prefix(3)) { option in
                    let isSelected = selectedId == option.id
                    Button {
                        onSelect?(option)
                    } label: {
                        HStack(alignment: .top, spacing: 11) {
                            Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundStyle(isSelected ? XiaoyaAccentContrast(brandGreen).onPaper : muted.opacity(0.6))
                                .padding(.top, 1)

                            VStack(alignment: .leading, spacing: 4) {
                                HStack(spacing: 7) {
                                    if !option.dimensionName.isEmpty {
                                        Text(XiaoyaTextSanitizer.clean(option.dimensionName))
                                            .font(.system(size: 13.5, weight: .bold, design: .rounded))
                                            .foregroundStyle(XiaoyaAccentContrast(brandGreen).onPaper)
                                            .padding(.horizontal, 7)
                                            .padding(.vertical, 2)
                                            .background(brandGreen.opacity(0.12), in: Capsule())
                                    }
                                    Text(strictnessLabel(option.strictnessLevel))
                                        .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                                        .foregroundStyle(strictnessColor(option.strictnessLevel))
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 2)
                                        .background(strictnessColor(option.strictnessLevel).opacity(0.12), in: Capsule())
                                }
                                Text(XiaoyaTextSanitizer.clean(option.title))
                                    .font(.system(size: 15.5, weight: .bold, design: .rounded))
                                    .foregroundStyle(ink)
                                    .multilineTextAlignment(.leading)
                                if !option.targetRule.isEmpty {
                                    Text(XiaoyaTextSanitizer.clean(option.targetRule))
                                        .font(.system(size: 14, weight: .medium, design: .rounded))
                                        .foregroundStyle(muted)
                                        .lineSpacing(3.5)
                                        .multilineTextAlignment(.leading)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(isSelected ? brandGreen.opacity(0.09) : Color.white, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 13, style: .continuous)
                                .stroke(isSelected ? brandGreen : ink.opacity(0.10), lineWidth: isSelected ? 1.8 : 1)
                        )
                    }
                    .buttonStyle(.plain)
                    .xiaoyaPointerHover()
                }
            }
        }
        .padding(15)
        .background(Color.white.opacity(0.70), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func strictnessLabel(_ level: Int) -> String {
        switch level {
        case 1: return "稳妥起步"
        case 3: return "进阶挑战"
        default: return "推荐标准"
        }
    }

    private func strictnessColor(_ level: Int) -> Color {
        switch level {
        case 1: return brandGreen
        case 3: return Color.orange
        default: return Color(red: 0.18, green: 0.45, blue: 0.78)
        }
    }
}

private struct HandwritingWeeklyComparisonCard: View {
    let comparison: ChineseStudyWeeklyComparison
    let brandGreen: Color
    let ink: Color
    let muted: Color

    var body: some View {
        let delta = comparison.totalDelta ?? 0
        let isUp = delta >= 0
        let deltaColor = isUp ? brandGreen : Color.orange
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("近 7 天复盘对比", systemImage: "chart.line.uptrend.xyaxis")
                    .font(.system(size: 16, weight: .bold, design: .rounded))
                    .foregroundStyle(ink)
                Spacer()
                if let recent = comparison.recentTotalAverage {
                    Text(String(format: "近一周均分 %.1f", recent))
                        .font(.system(size: 14, weight: .bold, design: .monospaced))
                        .foregroundStyle(ink)
                }
                if comparison.totalDelta != nil {
                    Text(String(format: "%@%.1f", isUp ? "+" : "", delta))
                        .font(.system(size: 14.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(deltaColor)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(deltaColor.opacity(0.12), in: Capsule())
                }
            }

            HStack(spacing: 10) {
                if !comparison.improvedDimensions.isEmpty {
                    HStack(spacing: 5) {
                        Image(systemName: "arrow.up.right.circle.fill")
                            .foregroundStyle(brandGreen)
                        Text("进步项：\(comparison.improvedDimensions.map(dimName).joined(separator: "、"))")
                            .font(.system(size: 14, weight: .semibold, design: .rounded))
                            .foregroundStyle(ink.opacity(0.86))
                    }
                }
                if !comparison.needsAttentionDimensions.isEmpty {
                    HStack(spacing: 5) {
                        Image(systemName: "exclamationmark.circle.fill")
                            .foregroundStyle(Color.orange)
                        Text("需关注：\(comparison.needsAttentionDimensions.map(dimName).joined(separator: "、"))")
                            .font(.system(size: 14, weight: .semibold, design: .rounded))
                            .foregroundStyle(ink.opacity(0.86))
                    }
                }
                Spacer(minLength: 0)
            }

            Text("近 7 天打卡 \(comparison.recentWindow.checkCount) 次 · 上一周期 \(comparison.priorWindow.checkCount) 次 · 设定目标 \(comparison.goalsChosenCount) 次")
                .font(.system(size: 13.5, weight: .medium, design: .rounded))
                .foregroundStyle(muted)
        }
        .padding(15)
        .background(Color.white, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(brandGreen.opacity(0.20), lineWidth: 1))
    }

    private func dimName(_ raw: String) -> String {
        switch raw {
        case "grid": return "占格"
        case "spacing": return "字距"
        case "structure": return "结构"
        case "mainStroke", "main_stroke": return "主笔"
        case "neatness": return "涂改"
        default: return raw
        }
    }
}

// MARK: - Dictation & Word Extraction Generative Boards (Desktop-Grade Typography)

private struct DictationGenerativeBoardWidget: View {
    let state: ChineseAIGradingVisualState
    let brandGreen: Color
    let ink: Color
    let muted: Color
    let onSelectPin: (String) -> Void

    private var total: Int { state.gradedWords.count }
    private var wrongCount: Int { state.gradedWords.filter { !$0.requiresConfirmation && $0.isWrong }.count }
    private var pendingCount: Int { state.gradedWords.filter(\.requiresConfirmation).count }
    private var correctCount: Int { max(0, total - wrongCount - pendingCount) }
    private var ratio: Double { total > pendingCount ? Double(correctCount) / Double(total - pendingCount) : 0 }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 18) {
                ZStack {
                    Circle().stroke(ink.opacity(0.08), lineWidth: 10)
                    Circle()
                        .trim(from: 0, to: total > 0 ? ratio : 0.1)
                        .stroke(brandGreen, style: StrokeStyle(lineWidth: 10, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(.spring(response: 0.5, dampingFraction: 0.8), value: ratio)
                    VStack(spacing: 0) {
                        Text(total > pendingCount ? "\(Int((ratio * 100).rounded()))%" : "…")
                            .font(.system(size: 24, weight: .heavy, design: .rounded))
                            .foregroundStyle(ink)
                        Text("正确率")
                            .font(.system(size: 14, weight: .bold, design: .rounded))
                            .foregroundStyle(muted)
                    }
                }
                .frame(width: 96, height: 96)

                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 10) {
                        metricChip("正确 \(correctCount) 题", tint: brandGreen)
                        if pendingCount > 0 { metricChip("待核对 \(pendingCount) 题", tint: .orange) }
                        metricChip("待订正 \(wrongCount) 题", tint: wrongCount > 0 ? Color.red.opacity(0.85) : muted)
                    }
                    Text(state.overallComment.isEmpty ? (state.isScanning ? "正在按题序核对纸面答案…" : "点击错题可在左侧纸面高亮核对") : XiaoyaTextSanitizer.clean(state.overallComment))
                        .font(.system(size: 14.5, weight: .medium, design: .rounded))
                        .foregroundStyle(ink.opacity(0.9))
                        .lineSpacing(4)
                }
                Spacer()
            }
            .padding(16)
            .background(Color.white, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(brandGreen.opacity(0.18), lineWidth: 1))

            ChineseEagerCardRows(items: state.gradedWords, minColumnWidth: 185, spacing: 10) { item in
                    let isUnmatched = item.requiresConfirmation
                    let accent: Color = isUnmatched ? Color.orange : (item.isWrong ? Color.red.opacity(0.85) : brandGreen)
                    let foreground = item.isWrong || isUnmatched ? accent : XiaoyaAccentContrast(brandGreen).onPaper
                    Button {
                        onSelectPin("word-\(item.text)")
                    } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 7) {
                                Image(systemName: isUnmatched ? "questionmark.circle.fill" : (item.isWrong ? "xmark.circle.fill" : "checkmark.circle.fill"))
                                    .font(.system(size: 15))
                                    .foregroundStyle(foreground)
                                Text(XiaoyaTextSanitizer.clean(item.text))
                                    .font(.system(size: 16.5, weight: .bold, design: .rounded))
                                    .foregroundStyle(ink)
                                Spacer()
                                if state.pageImages.count > 1, let pageIdx = item.pageIndex {
                                    Text("第\(pageIdx + 1)页")
                                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                                        .foregroundStyle(muted)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(ink.opacity(0.06), in: Capsule())
                                }
                                Text(isUnmatched ? "待核对" : errorBadge(item.errorType, isWrong: item.isWrong))
                                    .font(.system(size: 14, weight: .bold, design: .rounded))
                                    .foregroundStyle(foreground)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2.5)
                                    .background(accent.opacity(0.11), in: Capsule())
                            }
                            if item.isWrong && !item.recognizedText.isEmpty {
                                Text("纸面写成：\(XiaoyaTextSanitizer.clean(item.recognizedText))")
                                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                                    .foregroundStyle(Color.red.opacity(0.85))
                            }
                            if !item.reason.isEmpty {
                                Text(XiaoyaTextSanitizer.clean(item.reason))
                                    .font(.system(size: 13, weight: .medium, design: .rounded))
                                    .foregroundStyle(muted)
                                    .lineSpacing(3)
                                    .multilineTextAlignment(.leading)
                            }
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.white, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).stroke(accent.opacity(item.isWrong || isUnmatched ? 0.3 : 0.14), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .xiaoyaPointerHover()
            }
        }
    }

    private func metricChip(_ text: String, tint: Color) -> some View {
        Text(text)
            .font(.system(size: 13, weight: .bold, design: .rounded))
            .foregroundStyle(tint)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(tint.opacity(0.11), in: Capsule())
    }

    private func errorBadge(_ type: String, isWrong: Bool) -> String {
        switch type {
        case "missing": return "漏写"
        case "wrong_char": return "错别字"
        case "stroke_error": return "笔画误"
        case "homophone": return "同音字"
        case "pinyin": return "注音有误"
        case "group": return "组词有误"
        case "unmatched": return "待核对"
        default: return isWrong ? "有误" : "正确"
        }
    }
}

private struct RecitationGenerativeBoardWidget: View {
    let state: ChineseAIGradingVisualState
    let brandGreen: Color
    let ink: Color
    let muted: Color
    let onSelectPin: (String) -> Void

    private var total: Int { state.gradedRecitationItems.count }
    private var wrongCount: Int { state.gradedRecitationItems.filter { $0.isWrong && !$0.requiresConfirmation }.count }
    private var pendingCount: Int { state.gradedRecitationItems.filter(\.requiresConfirmation).count }
    private var correctCount: Int { max(0, total - wrongCount - pendingCount) }
    private var ratio: Double { total > pendingCount ? Double(correctCount) / Double(total - pendingCount) : 0 }

    private var sectionGroups: [(key: String, title: String, items: [ChineseRecitationAIGradeItem])] {
        let defs: [(String, String)] = [
            ("title", "标题与作者"),
            ("body", "正文逐句"),
            ("annotation", "字词注释（严格核对）"),
        ]
        return defs.compactMap { key, title in
            let subset: [ChineseRecitationAIGradeItem]
            if key == "title" {
                subset = state.gradedRecitationItems.filter { $0.section == "title" || $0.section == "author" }
            } else {
                subset = state.gradedRecitationItems.filter { $0.section == key }
            }
            return subset.isEmpty ? nil : (key, title, subset)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 18) {
                ZStack {
                    Circle().stroke(ink.opacity(0.08), lineWidth: 10)
                    Circle()
                        .trim(from: 0, to: total > 0 ? ratio : 0.1)
                        .stroke(brandGreen, style: StrokeStyle(lineWidth: 10, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(.spring(response: 0.5, dampingFraction: 0.8), value: ratio)
                    VStack(spacing: 0) {
                        Text(total > pendingCount ? "\(Int((ratio * 100).rounded()))%" : "…")
                            .font(.system(size: 24, weight: .heavy, design: .rounded))
                            .foregroundStyle(ink)
                        Text("正确率")
                            .font(.system(size: 14, weight: .bold, design: .rounded))
                            .foregroundStyle(muted)
                    }
                }
                .frame(width: 96, height: 96)

                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 10) {
                        metricChip("正确 \(correctCount) 项", tint: brandGreen)
                        if pendingCount > 0 { metricChip("待核对 \(pendingCount) 项", tint: .orange) }
                        metricChip("待订正 \(wrongCount) 项", tint: wrongCount > 0 ? Color.red.opacity(0.85) : muted)
                    }
                    Text(state.overallComment.isEmpty ? (state.isScanning ? "正在逐项核对标题、作者、正文与注释…" : "点击错项可在左侧原图高亮定位，确认后进入核对页") : XiaoyaTextSanitizer.clean(state.overallComment))
                        .font(.system(size: 15, weight: .medium, design: .rounded))
                        .foregroundStyle(ink.opacity(0.9))
                        .lineSpacing(4)
                }
                Spacer()
            }
            .padding(16)
            .background(Color.white, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(brandGreen.opacity(0.18), lineWidth: 1))

            ForEach(sectionGroups, id: \.key) { group in
                VStack(alignment: .leading, spacing: 10) {
                    Text(group.title)
                        .font(.system(size: 15, weight: .heavy, design: .rounded))
                        .foregroundStyle(ink)

                    VStack(spacing: 8) {
                        ForEach(group.items) { item in
                            let accent: Color = item.requiresConfirmation ? .orange : (item.isWrong ? Color.red.opacity(0.85) : brandGreen)
                            let foreground = item.isWrong ? accent : XiaoyaAccentContrast(brandGreen).onPaper
                            Button {
                                onSelectPin("rec-\(item.id)")
                            } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    HStack(spacing: 8) {
                                        Image(systemName: item.requiresConfirmation ? "questionmark.circle.fill" : (item.isWrong ? "xmark.circle.fill" : "checkmark.circle.fill"))
                                            .font(.system(size: 15))
                                            .foregroundStyle(foreground)
                                        Text(XiaoyaTextSanitizer.clean(item.label.isEmpty ? item.id : item.label))
                                            .font(.system(size: 15, weight: .bold, design: .rounded))
                                            .foregroundStyle(ink)
                                        Spacer()
                                        if state.pageImages.count > 1, let pageIdx = item.pageIndex {
                                            Text("第\(pageIdx + 1)页")
                                                .font(.system(size: 13, weight: .semibold, design: .rounded))
                                                .foregroundStyle(muted)
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 2)
                                                .background(ink.opacity(0.06), in: Capsule())
                                        }
                                        Text(item.requiresConfirmation ? "待核对" : recitationErrorBadge(item.errorType, isWrong: item.isWrong))
                                            .font(.system(size: 13.5, weight: .bold, design: .rounded))
                                            .foregroundStyle(foreground)
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 2.5)
                                            .background(accent.opacity(0.11), in: Capsule())
                                    }

                                    Text("标准：\(XiaoyaTextSanitizer.clean(item.expected))")
                                        .font(.system(size: 14.5, weight: .semibold, design: .rounded))
                                        .foregroundStyle(ink.opacity(0.88))
                                        .multilineTextAlignment(.leading)

                                    if !item.recognizedText.isEmpty {
                                        Text("手写：\(XiaoyaTextSanitizer.clean(item.recognizedText))")
                                            .font(.system(size: 14, weight: .semibold, design: .rounded))
                                            .foregroundStyle(item.isWrong ? Color.red.opacity(0.86) : muted)
                                            .multilineTextAlignment(.leading)
                                    }

                                    if !item.reason.isEmpty {
                                        Text(XiaoyaTextSanitizer.clean(item.reason))
                                            .font(.system(size: 13.5, weight: .medium, design: .rounded))
                                            .foregroundStyle(Color.red.opacity(0.82))
                                            .lineSpacing(3)
                                            .multilineTextAlignment(.leading)
                                    }
                                }
                                .padding(12)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(Color.white, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).stroke(accent.opacity(item.isWrong ? 0.34 : 0.15), lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                            .xiaoyaPointerHover()
                        }
                    }
                }
            }
        }
    }

    private func metricChip(_ text: String, tint: Color) -> some View {
        Text(text)
            .font(.system(size: 13.5, weight: .bold, design: .rounded))
            .foregroundStyle(tint)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(tint.opacity(0.11), in: Capsule())
    }

    private func recitationErrorBadge(_ type: String, isWrong: Bool) -> String {
        switch type {
        case "missing": return "漏写"
        case "wrong_char": return "错别字"
        case "stroke_error": return "笔画误"
        case "homophone": return "同音字"
        case "wrong_meaning": return "释义有误"
        case "typo_in_meaning": return "注释错别字"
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
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("已识取生字词语", systemImage: "text.magnifyingglass")
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .foregroundStyle(ink)
                Spacer()
                Text("\(state.extractedCandidates.count) 词")
                    .font(.system(size: 13.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(brandGreen)
            }
            if state.extractedCandidates.isEmpty {
                HStack(spacing: 10) {
                    if state.isScanning {
                        ProgressView().controlSize(.small).tint(brandGreen)
                    }
                    Text(state.isScanning ? "正在从课本画面中提取重点词语…" : "未识别到明显词语")
                        .font(.system(size: 14, weight: .medium, design: .rounded))
                        .foregroundStyle(muted)
                }
                .padding(.vertical, 12)
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 112), spacing: 10)], spacing: 10) {
                    ForEach(state.extractedCandidates, id: \.text) { cand in
                        VStack(spacing: 3) {
                            Text(cand.text)
                                .font(.system(size: 16.5, weight: .bold, design: .rounded))
                                .foregroundStyle(ink)
                            if !cand.pinyin.isEmpty {
                                Text(cand.pinyin)
                                    .font(.system(size: 15, weight: .medium))
                                    .foregroundStyle(muted)
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 9)
                        .frame(maxWidth: .infinity)
                        .background(Color.white, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).stroke(brandGreen.opacity(0.22), lineWidth: 1))
                    }
                }
            }
        }
        .padding(16)
        .background(Color.white.opacity(0.72), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}
