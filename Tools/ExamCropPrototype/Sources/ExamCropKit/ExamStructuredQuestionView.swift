import AppKit
import SwiftUI

// Keep workbench density unchanged while the reader uses the desktop type scale.
private protocol ExamReadingStyle {
    var reading: Bool { get }
}

extension ExamStructuredStemView: ExamReadingStyle {}
extension ExamStructuredSolutionView: ExamReadingStyle {}

private extension ExamReadingStyle {
    var captionFont: Font { reading ? XiaoyaType.system(XiaoyaType.subhead) : .caption2 }
    var detailFont: Font { reading ? XiaoyaType.system(XiaoyaType.body) : .caption }
    func pointSize(_ workbench: CGFloat) -> CGFloat { reading ? XiaoyaType.body : workbench }
    func tintColor(_ workbench: Color) -> Color { reading ? .accentColor : workbench }
    func displayText(_ value: String) -> String { reading ? ExamBankText.content(value) : value }
}

// MARK: - Unified Polished Screen Views for `ExamStructuredQuestion` (Schema v1)
// Shared across `ExamCropView` (Workbench cards) and `ExamQuestionBankView` (Bank detail inspector).

public struct ExamStructuredStemView: View {
    public let structured: ExamStructuredQuestion
    public let figureImages: [NSImage]
    public let compact: Bool
    fileprivate let reading: Bool

    @State private var zoomedFigureIndex: Int?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(
        structured: ExamStructuredQuestion,
        figureImages: [NSImage] = [],
        compact: Bool = false,
        reading: Bool = false
    ) {
        self.structured = structured
        self.figureImages = figureImages
        self.compact = compact
        self.reading = reading
    }

    private var bodyFontSize: CGFloat { reading ? XiaoyaType.pageTitle : (compact ? 12.5 : 13.5) }
    private var subFontSize: CGFloat { reading ? 18 : (compact ? 12.0 : 13.0) }

    public var body: some View {
        VStack(alignment: .leading, spacing: compact ? 8 : 11) {
            if let sec = structured.sectionLabel, !sec.isEmpty {
                Text(displayText(sec))
                    .font(captionFont.weight(.semibold))
                    .foregroundStyle(tintColor(.teal))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(tintColor(.teal).opacity(0.10), in: Capsule())
            }

            // 1. Shared Materials (Reading Prose, Annotations, Word Bank, Tables)
            ForEach(structured.materials) { material in
                materialBlockView(material)
            }

            // 2. Main Stem Body + Adaptive Side-Right Figure
            if !reading && structured.figureLayout == .sideRight && figureImages.count == 1 {
                HStack(alignment: .top, spacing: 12) {
                    mainBodyStack
                        .frame(maxWidth: .infinity, alignment: .leading)
                    figureCard(image: figureImages[0], index: 0, maxHeight: compact ? 88 : 126)
                        .frame(maxWidth: compact ? 120 : 175)
                }
            } else {
                mainBodyStack
                if !figureImages.isEmpty {
                    figuresGalleryView
                }
            }
        }
    }

    @ViewBuilder
    private var mainBodyStack: some View {
        VStack(alignment: .leading, spacing: compact ? 6 : 9) {
            if let leadIn = structured.leadIn, !leadIn.isEmpty {
                Text(displayText(leadIn))
                    .font(.system(size: bodyFontSize, weight: .medium))
                    .lineSpacing(reading ? 8 : 3.5)
                    .foregroundStyle(.primary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if !structured.stemParagraphs.isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(Array(structured.stemParagraphs.enumerated()), id: \.offset) { _, para in
                        Text(displayText(para))
                            .font(.system(size: bodyFontSize))
                            .lineSpacing(reading ? 8 : 4)
                            .foregroundStyle(.primary)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }

            if !structured.calcItems.isEmpty {
                calcGridView(structured.calcItems)
            }

            if !structured.options.isEmpty {
                optionsListView(structured.options)
            }

            if !structured.subQuestions.isEmpty {
                VStack(alignment: .leading, spacing: compact ? 7 : 10) {
                    ForEach(structured.subQuestions) { sq in
                        subQuestionView(sq)
                    }
                }
                .padding(.top, structured.materials.isEmpty ? 2 : 4)
            }
        }
    }

    // MARK: - Materials

    @ViewBuilder
    private func materialBlockView(_ material: ExamStructuredMaterial) -> some View {
        switch material.kind {
        case .prose:
            VStack(alignment: .leading, spacing: 6) {
                if let title = material.title, !title.isEmpty {
                    Text(displayText(title))
                        .font(.system(size: bodyFontSize + 0.5, weight: .bold))
                        .foregroundStyle(.primary)
                        .frame(maxWidth: .infinity, alignment: .center)
                }
                ForEach(Array(material.paragraphs.enumerated()), id: \.offset) { _, para in
                    Text(displayText(para))
                        .font(.system(size: pointSize(compact ? 12.0 : 13.0)))
                        .lineSpacing(4.5)
                        .foregroundStyle(.primary.opacity(0.90))
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(tintColor(.teal).opacity(0.055), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay(alignment: .leading) {
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(tintColor(.teal).opacity(0.55))
                    .frame(width: 3)
                    .padding(.vertical, 6)
                    .padding(.leading, 3)
            }

        case .annotations:
            VStack(alignment: .leading, spacing: 4) {
                Text(displayText(material.title ?? "注释"))
                    .font(captionFont.weight(.bold))
                    .foregroundStyle(.secondary)
                ForEach(Array(material.items.enumerated()), id: \.offset) { _, item in
                    Text(displayText(item))
                        .font(.system(size: pointSize(compact ? 11.2 : 12.0)))
                        .foregroundStyle(.secondary)
                        .lineSpacing(2.5)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.secondary.opacity(0.07), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

        case .wordBank:
            VStack(alignment: .leading, spacing: 5) {
                if let title = material.title, !title.isEmpty {
                    Text(displayText(title))
                        .font(captionFont.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 72), spacing: 6)], alignment: .leading, spacing: 6) {
                    ForEach(Array(material.items.enumerated()), id: \.offset) { _, word in
                        Text(displayText(word))
                            .font(.system(size: pointSize(12), weight: .medium))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
                            .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.primary.opacity(0.14), lineWidth: 0.7))
                    }
                }
            }
            .padding(8)
            .background(tintColor(.blue).opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(style: StrokeStyle(lineWidth: 0.9, dash: [4, 3])).foregroundStyle(tintColor(.blue).opacity(0.30)))

        case .table:
            VStack(alignment: .leading, spacing: 0) {
                if let title = material.title, !title.isEmpty {
                    Text(displayText(title))
                        .font(captionFont.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .padding(.bottom, 4)
                }
                ForEach(Array(material.tableRows.enumerated()), id: \.offset) { rIdx, row in
                    HStack(spacing: 0) {
                        ForEach(Array(row.enumerated()), id: \.offset) { cIdx, cell in
                            Text(displayText(cell))
                                .font(.system(size: pointSize(11.5), weight: rIdx == 0 ? .semibold : .regular))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 4)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            if cIdx + 1 < row.count {
                                Divider()
                            }
                        }
                    }
                    .background(rIdx == 0 ? Color.secondary.opacity(0.09) : Color.clear)
                    if rIdx + 1 < material.tableRows.count {
                        Divider()
                    }
                }
            }
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.primary.opacity(0.14), lineWidth: 0.8))
            .clipShape(RoundedRectangle(cornerRadius: 6))
        }
    }

    // MARK: - Calculation Grids (Oral / Vertical / Comparison)

    @ViewBuilder
    private func calcGridView(_ items: [ExamStructuredCalcItem]) -> some View {
        let style = items.first?.style ?? .box
        let cols: Int = {
            if reading { return min(items.count, 2) }
            if compact {
                return style == .circle ? 2 : (items.count <= 4 ? 2 : 2)
            }
            switch style {
            case .verticalArea: return min(4, max(2, items.count))
            case .circle: return 3
            case .box, .blank: return min(4, max(2, items.count))
            }
        }()

        LazyVGrid(
            columns: Array(repeating: GridItem(.flexible(), spacing: 8, alignment: .leading), count: cols),
            alignment: .leading,
            spacing: 7
        ) {
            ForEach(items) { item in
                HStack(spacing: 5) {
                    if item.starred {
                        Image(systemName: "star.fill")
                            .font(.system(size: pointSize(11), weight: .bold))
                            .foregroundStyle(tintColor(.orange))
                    }
                    Text(displayText(item.expression))
                        .font(.system(size: bodyFontSize, weight: .medium, design: .rounded))
                        .foregroundStyle(.primary)
                        .textSelection(.enabled)

                    if item.style == .box {
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .stroke(Color.primary.opacity(0.26), lineWidth: 0.9)
                            .frame(width: 28, height: 17)
                    } else if item.style == .verticalArea {
                        Text("竖式")
                            .font(.system(size: pointSize(9.5), weight: .medium))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1)
                            .background(Color.secondary.opacity(0.10), in: Capsule())
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(Color(nsColor: .textBackgroundColor).opacity(0.75), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .stroke(Color.primary.opacity(0.08), lineWidth: 0.7)
                )
            }
        }
    }

    // MARK: - Options & Sub-Questions

    @ViewBuilder
    private func optionsListView(_ options: [String]) -> some View {
        let allShort = options.allSatisfy { $0.count <= 14 }
        if allShort && options.count >= 2 && options.count <= 4 {
            HStack(spacing: 8) {
                ForEach(Array(options.enumerated()), id: \.offset) { _, opt in
                    optionChip(opt)
                }
                Spacer(minLength: 0)
            }
        } else {
            VStack(alignment: .leading, spacing: 5) {
                ForEach(Array(options.enumerated()), id: \.offset) { _, opt in
                    optionChip(opt)
                }
            }
        }
    }

    private func optionChip(_ raw: String) -> some View {
        Text(displayText(raw))
            .font(.system(size: subFontSize))
            .foregroundStyle(.primary.opacity(0.88))
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Color.secondary.opacity(0.07), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder
    private func subQuestionView(_ sq: ExamStructuredSubQuestion) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(displayText(sq.label))
                    .font(.system(size: subFontSize, weight: .bold, design: .rounded))
                    .foregroundStyle(Color.accentColor)
                if !sq.prompt.isEmpty {
                    Text(displayText(sq.prompt))
                        .font(.system(size: subFontSize))
                        .lineSpacing(reading ? 8 : 3.5)
                        .foregroundStyle(.primary)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Text("选出最佳答案")
                        .font(detailFont)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 4)
                if let status = sq.gradingStatus {
                    switch status {
                    case .correct:
                        Image(systemName: "checkmark.circle.fill")
                            .font(detailFont)
                            .foregroundStyle(tintColor(.green))
                    case .wrong:
                        Image(systemName: "xmark.circle.fill")
                            .font(detailFont)
                            .foregroundStyle(reading ? XiaoyaPalette.statusCoral : Color.red)
                    default:
                        EmptyView()
                    }
                }
            }

            if !sq.options.isEmpty {
                optionsListView(sq.options)
                    .padding(.leading, 18)
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(nsColor: .textBackgroundColor).opacity(0.55), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(Color.primary.opacity(0.07), lineWidth: 0.7)
        )
    }

    // MARK: - Adaptive Figures Gallery (Inline Horizontal Row / Centered Block)

    @ViewBuilder
    private var figuresGalleryView: some View {
        if reading {
            VStack(spacing: 10) {
                ForEach(Array(figureImages.enumerated()), id: \.offset) { index, image in
                    figureCard(image: image, index: index, maxHeight: 200)
                }
            }.padding(.top, 10)
        } else if structured.figureLayout == .inlineRow && figureImages.count >= 2 {
            let cols = min(max(2, structured.figureColumns), compact ? 3 : 5)
            LazyVGrid(
                columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: cols),
                spacing: 8
            ) {
                ForEach(Array(figureImages.enumerated()), id: \.offset) { idx, img in
                    figureCard(image: img, index: idx, maxHeight: compact ? 86 : 112)
                }
            }
        } else {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(Array(figureImages.enumerated()), id: \.offset) { idx, img in
                        figureCard(image: img, index: idx, maxHeight: compact ? 92 : 126)
                    }
                }
            }
        }
    }

    private func toggleZoom(_ index: Int) {
        withAnimation(XiaoyaMotion.resolve(XiaoyaMotion.panel, reduceMotion: reduceMotion)) {
            zoomedFigureIndex = zoomedFigureIndex == index ? nil : index
        }
    }

    private func figureCard(image: NSImage, index: Int, maxHeight: CGFloat) -> some View {
        let isZoomed = (zoomedFigureIndex == index)
        return Image(nsImage: image)
            .resizable()
            .scaledToFit()
            .frame(maxHeight: isZoomed ? maxHeight * 2.1 : maxHeight)
            .padding(5)
            .frame(maxWidth: .infinity)
            .background(Color.white, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(isZoomed ? Color.accentColor.opacity(0.55) : Color.primary.opacity(0.10), lineWidth: isZoomed ? 1.2 : 0.8)
            )
            .contentShape(Rectangle())
            .onTapGesture { toggleZoom(index) }
            .accessibilityAction { toggleZoom(index) }
            .xiaoyaPointerHover()
            .accessibilityLabel("题目配图 \(index + 1)")
            .help("点击放大/还原配图")
    }
}

// MARK: - Structured Solution View (Concise Answer + Monospaced Vertical Math Cards + Sub-Answers + Steps)

public struct ExamStructuredSolutionView: View {
    public let solution: ExamStructuredSolution
    public let showConciseAnswer: Bool
    public let compact: Bool
    fileprivate let reading: Bool

    public init(
        solution: ExamStructuredSolution,
        showConciseAnswer: Bool = true,
        compact: Bool = false,
        reading: Bool = false
    ) {
        self.solution = solution
        self.showConciseAnswer = showConciseAnswer
        self.compact = compact
        self.reading = reading
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: compact ? 7 : 10) {
            if showConciseAnswer, let ans = solution.conciseAnswer, !ans.isEmpty {
                HStack(alignment: .firstTextBaseline, spacing: 7) {
                    Text("参考答案")
                        .font(captionFont.weight(.bold))
                        .foregroundStyle(tintColor(.indigo))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(tintColor(.indigo).opacity(0.14), in: Capsule())
                    Text(displayText(ans))
                        .font(.system(size: pointSize(compact ? 12.2 : 13.0), weight: .semibold))
                        .foregroundStyle(.primary)
                        .lineSpacing(3)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 7)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(tintColor(.indigo).opacity(0.07), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }

            // Group consecutive `.verticalMath` blocks into a clean horizontal card shelf!
            let segments = groupedSegments(from: solution.blocks)
            ForEach(Array(segments.enumerated()), id: \.offset) { _, seg in
                switch seg {
                case .verticalMathRow(let mathBlocks):
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(alignment: .top, spacing: 10) {
                            ForEach(mathBlocks) { block in
                                verticalMathCard(block)
                            }
                        }
                    }
                case .single(let block):
                    solutionBlockView(block)
                }
            }

            if let tip = solution.keyTip, !tip.isEmpty {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "sparkles")
                        .font(detailFont)
                        .foregroundStyle(tintColor(.orange))
                        .padding(.top, 1)
                    Text(displayText(tip))
                        .font(.system(size: pointSize(12)))
                        .foregroundStyle(.primary.opacity(0.88))
                        .textSelection(.enabled)
                }
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(tintColor(.orange).opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
            }

            if !solution.knowledgePoints.isEmpty, reading {
                Text(displayText(solution.knowledgePoints.joined(separator: " · ")))
                    .font(captionFont).foregroundStyle(.secondary)
            } else if !solution.knowledgePoints.isEmpty {
                HStack(spacing: 5) {
                    ForEach(solution.knowledgePoints, id: \.self) { kp in
                        Text("# \(kp)")
                            .font(captionFont.weight(.medium))
                            .foregroundStyle(tintColor(.teal))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(tintColor(.teal).opacity(0.10), in: Capsule())
                    }
                }
            }
        }
    }

    private enum SolutionSegment {
        case verticalMathRow([ExamSolutionBlock])
        case single(ExamSolutionBlock)
    }

    private func groupedSegments(from blocks: [ExamSolutionBlock]) -> [SolutionSegment] {
        var result: [SolutionSegment] = []
        var pendingMath: [ExamSolutionBlock] = []
        for b in blocks {
            if b.type == .verticalMath {
                pendingMath.append(b)
            } else {
                if !pendingMath.isEmpty {
                    result.append(.verticalMathRow(pendingMath))
                    pendingMath.removeAll()
                }
                result.append(.single(b))
            }
        }
        if !pendingMath.isEmpty {
            result.append(.verticalMathRow(pendingMath))
        }
        return result
    }

    private func verticalMathCard(_ block: ExamSolutionBlock) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            if let title = block.title, !title.isEmpty {
                Text(displayText(title))
                    .font(captionFont.weight(.semibold))
                    .foregroundStyle(tintColor(.indigo))
            }
            Text(displayText(block.content ?? ""))
                .font(.system(size: pointSize(compact ? 11.5 : 12.5), weight: .medium, design: .monospaced))
                .lineSpacing(2)
                .foregroundStyle(.primary)
                .textSelection(.enabled)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .stroke(tintColor(.indigo).opacity(0.18), lineWidth: 0.9)
        )
    }

    @ViewBuilder
    private func solutionBlockView(_ block: ExamSolutionBlock) -> some View {
        switch block.type {
        case .verticalMath:
            verticalMathCard(block)

        case .equation:
            Text(displayText(block.content ?? ""))
                .font(.system(size: pointSize(compact ? 12.2 : 13.0), weight: .semibold, design: .monospaced))
                .foregroundStyle(tintColor(.indigo))
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(tintColor(.indigo).opacity(0.06), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                .textSelection(.enabled)

        case .bulletList:
            VStack(alignment: .leading, spacing: 5) {
                ForEach(Array(block.items.enumerated()), id: \.offset) { _, item in
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Circle()
                            .fill(tintColor(.indigo).opacity(0.65))
                            .frame(width: 4.5, height: 4.5)
                            .offset(y: -2)
                        Text(displayText(item))
                            .font(.system(size: pointSize(compact ? 12.0 : 12.5)))
                            .lineSpacing(reading ? 8 : 3.5)
                            .foregroundStyle(.primary.opacity(0.88))
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(tintColor(.indigo).opacity(0.045), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

        case .subAnswer:
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    if let label = block.label, !label.isEmpty {
                        Text(displayText(label))
                            .font(detailFont.weight(.bold))
                            .foregroundStyle(tintColor(.indigo))
                    }
                    if let ans = block.answer, !ans.isEmpty {
                        Text(displayText(ans))
                            .font(detailFont.weight(.semibold))
                            .foregroundStyle(tintColor(.teal))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1)
                            .background(tintColor(.teal).opacity(0.10), in: Capsule())
                            .textSelection(.enabled)
                    }
                }
                if let exp = block.content, !exp.isEmpty {
                    Text(displayText(exp))
                        .font(.system(size: pointSize(compact ? 12.0 : 12.5)))
                        .lineSpacing(reading ? 8 : 3.5)
                        .foregroundStyle(.primary.opacity(0.86))
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(tintColor(.indigo).opacity(0.045), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

        case .figure:
            VStack(alignment: .leading, spacing: 5) {
                if let path = block.assetPath,
                   let img = ExamQuestionBankStore.shared.loadNSImage(relativePath: path) {
                    Image(nsImage: img)
                        .resizable()
                        .scaledToFit()
                        .frame(maxHeight: compact ? 110 : 160)
                        .padding(6)
                        .background(Color.white, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .stroke(tintColor(.indigo).opacity(0.18), lineWidth: 0.8)
                        )
                }
                if let caption = block.label ?? block.content, !caption.isEmpty {
                    Text(displayText(caption))
                        .font(captionFont)
                        .foregroundStyle(.secondary)
                }
            }

        case .text:
            Text(displayText(block.content ?? ""))
                .font(.system(size: pointSize(compact ? 12.0 : 12.5)))
                .lineSpacing(reading ? 8 : 3.5)
                .foregroundStyle(.primary.opacity(0.88))
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
