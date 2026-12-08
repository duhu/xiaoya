import SwiftUI

struct HomeworkMotionPreviewState {
    struct Sample: Identifiable, Equatable {
        let id: String
        let title: String
    }

    private static let titles = [
        "语文 · 抄写词语",
        "数学 · 口算 20 题",
        "英语 · 读课文两遍",
        "阅读 · 读第 12 页",
        "语文 · 朗读古诗",
        "数学 · 练习册第 16 页",
        "科学 · 记录植物的变化",
        "英语 · 复习本周单词",
    ]

    private(set) var samples: [Sample] = []
    private(set) var latestInsertedID: String?
    private var nextTitleIndex = 0

    mutating func addSample() {
        let sample = Sample(id: UUID().uuidString, title: Self.titles[nextTitleIndex])
        nextTitleIndex = (nextTitleIndex + 1) % Self.titles.count
        samples.insert(sample, at: 0)
        latestInsertedID = sample.id
    }

    mutating func complete(_ sample: Sample) {
        samples.removeAll { $0.id == sample.id }
    }
}

struct NativeHomeworkMotionPreview: View {
    private struct FallingSample: Identifiable {
        let sample: HomeworkMotionPreviewState.Sample
        let heightAboveEdge: CGFloat

        var id: String { sample.id }
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var fallingSamples: [FallingSample] = []
    @State private var scrollTop: CGFloat = 0

    let samples: [HomeworkMotionPreviewState.Sample]
    let latestInsertedID: String?
    let accent: Color
    let ink: Color
    let onComplete: (HomeworkMotionPreviewState.Sample) -> Void

    init(
        samples: [HomeworkMotionPreviewState.Sample], latestInsertedID: String?, accent: Color, ink: Color,
        onComplete: @escaping (HomeworkMotionPreviewState.Sample) -> Void
    ) {
        self.samples = samples
        self.latestInsertedID = latestInsertedID
        self.accent = accent
        self.ink = ink
        self.onComplete = onComplete
    }

    init(state: Binding<HomeworkMotionPreviewState>, accent: Color, ink: Color) {
        self.init(samples: state.wrappedValue.samples, latestInsertedID: state.wrappedValue.latestInsertedID,
                  accent: accent, ink: ink, onComplete: { state.wrappedValue.complete($0) })
    }

    var body: some View {
        GeometryReader { geometry in
            let desktopWidth = geometry.size.width
            let width = min(420, desktopWidth * 0.29, max(200, desktopWidth / 2 - 216))
            let rowHeight = min(72, max(54, desktopWidth * 0.052))
            let paperHeight = CGFloat(samples.count) * rowHeight
            let visibleRows = max(1, (geometry.size.height * 0.62 / rowHeight).rounded(.down))
            let visibleHeight = min(paperHeight, visibleRows * rowHeight)
            let canScroll = paperHeight > visibleHeight

            ScrollViewReader { scroll in
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(samples) { sample in
                            Button {
                                complete(sample, rowHeight: rowHeight, visibleHeight: visibleHeight)
                            } label: {
                                strip(sample, rowHeight: rowHeight)
                            }
                            .buttonStyle(.plain)
                            .help(sample.title)
                            .accessibilityLabel("完成 \(sample.title)")
                            .transition(rowTransition(rowHeight: rowHeight))
                        }
                    }
                }
                .scrollDisabled(!canScroll)
                .scrollIndicators(canScroll ? .automatic : .hidden)
                .onScrollGeometryChange(for: CGFloat.self, of: { $0.visibleRect.minY }) { _, top in
                    scrollTop = top
                }
                .onChange(of: latestInsertedID) { _, newID in
                    guard canScroll, let newID else { return }
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.28)) {
                        scroll.scrollTo(newID, anchor: .top)
                    }
                }
            }
            .frame(width: width, height: visibleHeight)
            .animation(reduceMotion ? .easeOut(duration: 0.12) : .spring(duration: 0.44, bounce: 0.10),
                       value: samples)
            .overlay(alignment: .bottom) {
                ForEach(fallingSamples) { falling in
                    HomeworkPaperDrop(
                        heightAboveEdge: falling.heightAboveEdge,
                        rowHeight: rowHeight,
                        onFinished: { fallingSamples.removeAll { $0.id == falling.id } }
                    ) {
                        strip(falling.sample, rowHeight: rowHeight, isChecked: true)
                    }
                }
            }
            .overlay(alignment: .bottom) {
                if !samples.isEmpty || !fallingSamples.isEmpty {
                    // The visible lip marks where the paper goes under the desktop.
                    Capsule()
                        .fill(ink.opacity(0.27))
                        .frame(height: 2)
                        .padding(.horizontal, 3)
                        .allowsHitTesting(false)
                }
            }
            .padding(.trailing, 18)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
            .clipped()
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("今日作业")
        .accessibilityHidden(samples.isEmpty)
    }

    private func rowTransition(rowHeight: CGFloat) -> AnyTransition {
        reduceMotion ? .opacity : .asymmetric(insertion: .offset(y: rowHeight + 4), removal: .identity)
    }

    private func complete(
        _ sample: HomeworkMotionPreviewState.Sample,
        rowHeight: CGFloat,
        visibleHeight: CGFloat
    ) {
        guard !fallingSamples.contains(where: { $0.id == sample.id }),
              let index = samples.firstIndex(of: sample) else { return }
        if !reduceMotion {
            let taskBottom = CGFloat(index + 1) * rowHeight - scrollTop
            let heightAboveEdge = visibleHeight - taskBottom
            fallingSamples.append(FallingSample(sample: sample, heightAboveEdge: heightAboveEdge))
        }
        onComplete(sample)
    }

    private func strip(
        _ sample: HomeworkMotionPreviewState.Sample,
        rowHeight: CGFloat,
        isChecked: Bool = false
    ) -> some View {
        HStack(spacing: 12) {
            HomeworkHandwrittenCheck(accent: accent, isChecked: isChecked)
                .frame(width: rowHeight * 0.42, height: rowHeight * 0.42)
                .accessibilityHidden(true)

            Text(sample.title)
                .font(.custom("STKaiti", size: rowHeight * 0.37, relativeTo: .body))
                .foregroundStyle(ink)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
        }
        .padding(.leading, 16)
        .padding(.trailing, 22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: rowHeight - 3)
        .background {
            HomeworkPaperSurface(accent: accent, isChecked: isChecked)
                .clipShape(HomeworkPaperTagShape())
        }
        .contentShape(HomeworkPaperTagShape())
        .padding(.top, 3)
    }
}

private struct HomeworkPaperTagShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: 0, y: 6))
        path.addQuadCurve(to: CGPoint(x: 7, y: 0), control: .zero)
        path.addLine(to: CGPoint(x: rect.maxX - 13, y: 0))
        path.addLine(to: CGPoint(x: rect.maxX, y: 11))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - 4))
        path.addQuadCurve(to: CGPoint(x: rect.maxX - 4, y: rect.maxY),
                          control: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: 4, y: rect.maxY))
        path.addQuadCurve(to: CGPoint(x: 0, y: rect.maxY - 4), control: CGPoint(x: 0, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

private struct HomeworkInkCheck: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width
        let h = rect.height
        var path = Path()
        path.move(to: CGPoint(x: w * 0.13, y: h * 0.50))
        path.addQuadCurve(to: CGPoint(x: w * 0.40, y: h * 0.78),
                          control: CGPoint(x: w * 0.27, y: h * 0.52))
        path.addQuadCurve(to: CGPoint(x: w * 0.90, y: h * 0.20),
                          control: CGPoint(x: w * 0.66, y: h * 0.33))
        return path
    }
}

private struct HomeworkHandwrittenCheck: View {
    let accent: Color
    let isChecked: Bool

    @State private var progress: CGFloat = 0

    var body: some View {
        let guide = StrokeStyle(lineWidth: 2.1, lineCap: .round, lineJoin: .round, dash: [2, 3.2])
        let brush = StrokeStyle(lineWidth: 3.5, lineCap: .round, lineJoin: .round)
        ZStack {
            HomeworkInkCheck().stroke(accent.opacity(0.55), style: guide)
            if isChecked {
                HomeworkInkCheck()
                    .trim(from: 0, to: progress)
                    .stroke(accent, style: brush)
                    .task {
                        withAnimation(.easeOut(duration: 0.14)) { progress = 1 }
                    }
            }
        }
    }
}

private struct HomeworkPaperSurface: View {
    @Environment(\.colorScheme) private var colorScheme

    let accent: Color
    let isChecked: Bool

    var body: some View {
        let isDark = colorScheme == .dark
        let top = isDark ? Color(red: 0.26, green: 0.27, blue: 0.22) : Color(red: 1, green: 0.975, blue: 0.88)
        let bottom = isDark ? Color(red: 0.18, green: 0.19, blue: 0.15) : Color(red: 0.95, green: 0.89, blue: 0.75)
        let edge = isDark ? Color(red: 0.33, green: 0.30, blue: 0.21) : Color(red: 0.72, green: 0.60, blue: 0.41)
        LinearGradient(colors: [top, bottom], startPoint: .topLeading, endPoint: .bottomTrailing)
            .overlay {
                Canvas { context, size in
                    var fibers = Path()
                    var seed: UInt32 = 707
                    func scatter() -> CGFloat {
                        seed = 1_664_525 &* seed &+ 1_013_904_223
                        return CGFloat(seed >> 8) / 16_777_216
                    }
                    for _ in 0..<Int(size.width * size.height / 42) {
                        let x = scatter() * size.width
                        let y = scatter() * size.height
                        let length = 0.5 + scatter() * 2
                        fibers.move(to: CGPoint(x: x, y: y))
                        fibers.addQuadCurve(to: CGPoint(x: x + length, y: y + scatter() - 0.5),
                                            control: CGPoint(x: x + length / 2, y: y + 0.35))
                    }
                    let fiber = isDark ? Color.white.opacity(0.13) : Color(red: 0.38, green: 0.26, blue: 0.12).opacity(0.17)
                    context.stroke(fibers, with: .color(fiber), lineWidth: 0.55)
                }
            }
            .overlay {
                if isChecked {
                    Rectangle().fill(accent.opacity(0.13))
                }
            }
            .overlay(alignment: .top) {
                Rectangle().fill(.white.opacity(0.45)).frame(height: 1)
            }
            .overlay(alignment: .bottom) {
                LinearGradient(colors: [edge.opacity(0.34), edge], startPoint: .top, endPoint: .bottom)
                    .frame(height: 3)
            }
            .allowsHitTesting(false)
    }
}

private struct HomeworkPaperDrop<Strip: View>: View {
    let heightAboveEdge: CGFloat
    let rowHeight: CGFloat
    let onFinished: () -> Void
    @ViewBuilder let strip: () -> Strip

    @State private var isFalling = false

    var body: some View {
        strip()
            .rotation3DEffect(.degrees(isFalling ? 16 : 0), axis: (x: 1, y: 0, z: 0), anchor: .bottom)
            .offset(y: isFalling ? rowHeight + 4 : -heightAboveEdge)
            .accessibilityHidden(true)
            .allowsHitTesting(false)
            .task {
                do {
                    try await Task.sleep(for: .milliseconds(120))
                } catch {
                    return
                }
                withAnimation(.timingCurve(0.38, 0.02, 0.67, 1, duration: 0.40), completionCriteria: .removed) {
                    isFalling = true
                } completion: {
                    onFinished()
                }
            }
    }
}
