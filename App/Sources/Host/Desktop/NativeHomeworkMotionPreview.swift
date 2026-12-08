import AppKit
import SwiftUI

// MARK: - Homework Block Tower State (Shared by Dev Preview & Live Family Homework)

struct HomeworkMotionPreviewState {
    struct Sample: Identifiable, Equatable, Sendable {
        let id: String
        let subject: String
        let body: String

        var title: String {
            subject.isEmpty ? body : "\(subject) · \(body)"
        }

        var focusGoalTitle: String {
            let trimmedBody = body.trimmingCharacters(in: .whitespacesAndNewlines)
            if subject.isEmpty || subject == "其他" {
                return String(trimmedBody.prefix(16))
            }
            return String("\(subject)·\(trimmedBody)".prefix(16))
        }

        init(id: String, subject: String, body: String) {
            self.id = id
            self.subject = subject
            self.body = body
        }

        init(id: String, title: String) {
            let parts = title.split(separator: "·", maxSplits: 1).map {
                String($0).trimmingCharacters(in: .whitespacesAndNewlines)
            }
            if parts.count == 2 {
                self.id = id
                self.subject = parts[0]
                self.body = parts[1]
            } else {
                self.id = id
                self.subject = "其他"
                self.body = title
            }
        }
    }

    private static let presetSamples: [(String, String)] = [
        ("语文", "抄写词语两遍"),
        ("数学", "口算 20 题"),
        ("英语", "跟读课文两遍"),
        ("阅读", "自由阅读 15 分钟"),
        ("语文", "背诵古诗一首"),
        ("数学", "练习册第 16 页"),
        ("科学", "记录植物发芽变化"),
        ("英语", "复习本周单词"),
    ]

    private(set) var samples: [Sample] = []
    private(set) var latestInsertedID: String?
    private(set) var pendingUndo: HomeworkUndoBanner?
    private var lastRemoved: (sample: Sample, index: Int)?
    private var nextTitleIndex = 0

    mutating func addSample() {
        let (subj, body) = Self.presetSamples[nextTitleIndex]
        let sample = Sample(id: UUID().uuidString, subject: subj, body: body)
        nextTitleIndex = (nextTitleIndex + 1) % Self.presetSamples.count
        samples.insert(sample, at: 0)
        latestInsertedID = sample.id
    }

    mutating func complete(_ sample: Sample) {
        guard let idx = samples.firstIndex(of: sample) else { return }
        samples.remove(at: idx)
        lastRemoved = (sample, idx)
        pendingUndo = HomeworkUndoBanner(id: sample.id, title: sample.body)
    }

    mutating func undoLastComplete() {
        guard let removed = lastRemoved else { return }
        let safeIdx = min(removed.index, samples.count)
        samples.insert(removed.sample, at: safeIdx)
        latestInsertedID = removed.sample.id
        lastRemoved = nil
        pendingUndo = nil
    }

    mutating func dismissUndo(id: String) {
        if pendingUndo?.id == id {
            pendingUndo = nil
            lastRemoved = nil
        }
    }
}

// MARK: - Subject Tints

enum HomeworkSubjectStyle {
    static func color(for subject: String) -> Color {
        switch subject {
        case "语文": return Color(red: 0.90, green: 0.49, blue: 0.24) // warm apricot
        case "数学": return Color(red: 0.18, green: 0.56, blue: 0.89) // crisp cerulean
        case "英语": return Color(red: 0.54, green: 0.42, blue: 0.86) // soft lavender
        case "阅读": return Color(red: 0.13, green: 0.65, blue: 0.48) // forest jade
        case "科学": return Color(red: 0.10, green: 0.64, blue: 0.72) // aqua teal
        default: return Color(red: 0.44, green: 0.52, blue: 0.54)     // calm slate
        }
    }

    static func symbol(for subject: String) -> String {
        switch subject {
        case "语文": return "book.closed.fill"
        case "数学": return "function"
        case "英语": return "textformat.abc"
        case "阅读": return "book.fill"
        case "科学": return "atom"
        default: return "checklist"
        }
    }
}

// MARK: - Liquid Glass Homework Block Tower (Gravity-Drop Match-3 Feel)

struct NativeHomeworkMotionPreview: View {
    private struct BurstEvent: Identifiable {
        let id = UUID()
        let color: Color
        let offsetYFromBottom: CGFloat
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let samples: [HomeworkMotionPreviewState.Sample]
    let latestInsertedID: String?
    let pendingUndo: HomeworkUndoBanner?
    let accent: Color
    let ink: Color
    let onComplete: (HomeworkMotionPreviewState.Sample) -> Void
    let onUndo: (() -> Void)?
    let onStartFocus: ((HomeworkMotionPreviewState.Sample) -> Void)?

    @State private var hoveredID: String?
    @State private var bursts: [BurstEvent] = []
    @State private var scrollTop: CGFloat = 0
    @State private var showAllClearedBadge = false
    @State private var allClearedTask: Task<Void, Never>?
    @State private var crownBounce = false

    static func towerWidth(for desktopWidth: CGFloat) -> CGFloat {
        min(296, max(228, desktopWidth * 0.225))
    }

    init(
        samples: [HomeworkMotionPreviewState.Sample],
        latestInsertedID: String?,
        pendingUndo: HomeworkUndoBanner? = nil,
        accent: Color,
        ink: Color,
        onComplete: @escaping (HomeworkMotionPreviewState.Sample) -> Void,
        onUndo: (() -> Void)? = nil,
        onStartFocus: ((HomeworkMotionPreviewState.Sample) -> Void)? = nil
    ) {
        self.samples = samples
        self.latestInsertedID = latestInsertedID
        self.pendingUndo = pendingUndo
        self.accent = accent
        self.ink = ink
        self.onComplete = onComplete
        self.onUndo = onUndo
        self.onStartFocus = onStartFocus
    }

    var body: some View {
        GeometryReader { geometry in
            let desktopW = geometry.size.width
            let desktopH = geometry.size.height
            let towerWidth = Self.towerWidth(for: desktopW)
            let rowHeight: CGFloat = 56
            let rowSpacing: CGFloat = 6
            let stepHeight = rowHeight + rowSpacing
            let maxVisibleRows = max(3, Int(floor((desktopH * 0.56) / stepHeight)))
            let visibleCount = min(samples.count, maxVisibleRows)
            let stackHeight: CGFloat = samples.isEmpty
                ? 0
                : CGFloat(visibleCount) * rowHeight + CGFloat(max(0, visibleCount - 1)) * rowSpacing
            let canScroll = samples.count > maxVisibleRows

            let gravitySpring: Animation = reduceMotion
                ? .easeOut(duration: 0.16)
                : .spring(response: 0.44, dampingFraction: 0.68, blendDuration: 0.08)

            ZStack(alignment: .bottomTrailing) {
                // Main bottom-anchored tower: crown + blocks + grounding shelf.
                // Undo toast lives in a separate layer below so it NEVER shifts the tower's Y anchor!
                VStack(alignment: .trailing, spacing: 8) {
                    if showAllClearedBadge && samples.isEmpty {
                        allClearedCelebrationPill
                            .transition(.opacity.combined(with: .scale(scale: 0.90)).combined(with: .offset(y: 12)))
                    }

                    if !samples.isEmpty {
                        towerCrownPill(count: samples.count)
                            .transition(.opacity.combined(with: .scale(scale: 0.92, anchor: .bottom)))
                    }

                    if !samples.isEmpty {
                        ScrollViewReader { scroll in
                            ScrollView {
                                VStack(spacing: rowSpacing) {
                                    ForEach(samples) { sample in
                                        HomeworkGlassBlockRow(
                                            sample: sample,
                                            height: rowHeight,
                                            isHovered: hoveredID == sample.id,
                                            ink: ink,
                                            accent: accent,
                                            canStartFocus: onStartFocus != nil,
                                            onComplete: {
                                                triggerBlockComplete(
                                                    sample,
                                                    stepHeight: stepHeight,
                                                    visibleHeight: stackHeight
                                                )
                                            },
                                            onStartFocus: {
                                                onStartFocus?(sample)
                                            }
                                        )
                                        .id(sample.id)
                                        .onHover { hovering in
                                            hoveredID = hovering ? sample.id : (hoveredID == sample.id ? nil : hoveredID)
                                        }
                                        .transition(
                                            reduceMotion
                                                ? .opacity
                                                : .asymmetric(
                                                    insertion: .opacity
                                                        .combined(with: .scale(scale: 0.92, anchor: .top))
                                                        .combined(with: .offset(y: -18)),
                                                    removal: .opacity
                                                        .combined(with: .scale(scale: 0.84, anchor: .center))
                                                )
                                        )
                                    }
                                }
                                .padding(.vertical, 2)
                            }
                            .scrollDisabled(!canScroll)
                            .scrollIndicators(canScroll ? .automatic : .hidden)
                            .onScrollGeometryChange(for: CGFloat.self, of: { $0.visibleRect.minY }) { _, top in
                                scrollTop = top
                            }
                            .onChange(of: latestInsertedID) { _, newID in
                                guard canScroll, let newID else { return }
                                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.25)) {
                                    scroll.scrollTo(newID, anchor: .top)
                                }
                            }
                        }
                        .frame(width: towerWidth, height: stackHeight + 4)

                        Capsule()
                            .fill(ink.opacity(0.18))
                            .frame(width: towerWidth - 16, height: 2.5)
                            .padding(.horizontal, 8)
                            .transition(.opacity)
                    }
                }
                .animation(gravitySpring, value: samples)
                .animation(.easeInOut(duration: 0.30), value: showAllClearedBadge)
                .padding(.trailing, 18)
                .padding(.bottom, 86)

                // Sparkle bursts live outside `if !samples.isEmpty` so the final block's burst plays completely!
                ZStack(alignment: .bottom) {
                    ForEach(bursts) { burst in
                        HomeworkSparkleBurst(color: burst.color)
                            .offset(y: -burst.offsetYFromBottom)
                            .allowsHitTesting(false)
                    }
                }
                .frame(width: towerWidth, height: 1)
                .padding(.trailing, 18)
                .padding(.bottom, 96)
                .allowsHitTesting(false)

                // 3-second Undo capsule docked independently below the tower shelf (zero layout jump)
                if let undo = pendingUndo, let onUndo {
                    undoToastPill(undo: undo, onUndo: onUndo)
                        .padding(.trailing, 18)
                        .padding(.bottom, 40)
                        .transition(.opacity.combined(with: .offset(y: 6)))
                        .animation(.easeInOut(duration: 0.22), value: pendingUndo?.id)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("今日作业塔")
        .accessibilityHidden(samples.isEmpty && pendingUndo == nil && !showAllClearedBadge)
        .onChange(of: samples.count) { oldCount, newCount in
            if newCount < oldCount {
                triggerCrownBounce()
                if newCount == 0 {
                    triggerAllClearedCelebration()
                }
            } else if newCount > 0 {
                allClearedTask?.cancel()
                showAllClearedBadge = false
            }
        }
        .onDisappear {
            allClearedTask?.cancel()
        }
    }

    // MARK: - Subviews

    private func towerCrownPill(count: Int) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "leaf.fill")
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(Color(red: 0.13, green: 0.65, blue: 0.48))
                .scaleEffect(crownBounce ? 1.28 : 1.0)
                .rotationEffect(.degrees(crownBounce ? -12 : 0))

            Text("今日作业")
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .foregroundStyle(ink.opacity(0.76))

            Text("还剩 \(count) 项")
                .font(.system(size: 11, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(ink)
                .contentTransition(.numericText())
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 5.5)
        .xiaoyaLiquidGlass(in: Capsule())
        .shadow(color: .black.opacity(0.08), radius: 6, y: 2)
        .animation(.spring(response: 0.32, dampingFraction: 0.55), value: crownBounce)
    }

    private func undoToastPill(undo: HomeworkUndoBanner, onUndo: @escaping () -> Void) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color(red: 0.13, green: 0.65, blue: 0.48))

            Text("已完成「\(undo.title)」")
                .font(.system(size: 11.5, weight: .medium, design: .rounded))
                .foregroundStyle(ink.opacity(0.86))
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: 156, alignment: .leading)

            Button {
                onUndo()
            } label: {
                Text("撤销")
                    .font(.system(size: 11.5, weight: .bold, design: .rounded))
                    .foregroundStyle(accent)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(accent.opacity(0.14), in: Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 6.5)
        .xiaoyaLiquidGlass(in: Capsule())
        .shadow(color: .black.opacity(0.12), radius: 10, y: 4)
    }

    private var allClearedCelebrationPill: some View {
        HStack(spacing: 6) {
            Image(systemName: "sparkles")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(Color(red: 0.94, green: 0.66, blue: 0.14))
            Text("今日作业全部清空！")
                .font(.system(size: 12.5, weight: .bold, design: .rounded))
                .foregroundStyle(ink)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8.5)
        .xiaoyaLiquidGlass(in: Capsule())
        .shadow(color: .black.opacity(0.12), radius: 12, y: 4)
    }

    // MARK: - Feedback Helpers

    private func triggerBlockComplete(
        _ sample: HomeworkMotionPreviewState.Sample,
        stepHeight: CGFloat,
        visibleHeight: CGFloat
    ) {
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .default)
        if !reduceMotion, let idx = samples.firstIndex(of: sample) {
            let yFromTop = CGFloat(idx) * stepHeight + stepHeight * 0.5 - scrollTop
            let fromBottom = max(24, min(visibleHeight, visibleHeight - yFromTop))
            let event = BurstEvent(
                color: HomeworkSubjectStyle.color(for: sample.subject),
                offsetYFromBottom: fromBottom
            )
            bursts.append(event)
            let burstId = event.id
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(650))
                bursts.removeAll { $0.id == burstId }
            }
        }
        onComplete(sample)
    }

    private func triggerCrownBounce() {
        guard !reduceMotion else { return }
        crownBounce = true
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(260))
            crownBounce = false
        }
    }

    private func triggerAllClearedCelebration() {
        allClearedTask?.cancel()
        showAllClearedBadge = true
        NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .default)
        allClearedTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(2400))
            guard !Task.isCancelled else { return }
            showAllClearedBadge = false
        }
    }
}

// MARK: - Single Tactile Liquid Glass Homework Block

private struct HomeworkGlassBlockRow: View {
    let sample: HomeworkMotionPreviewState.Sample
    let height: CGFloat
    let isHovered: Bool
    let ink: Color
    let accent: Color
    let canStartFocus: Bool
    let onComplete: () -> Void
    let onStartFocus: () -> Void

    @State private var isCheckHovered = false

    private var subjectColor: Color {
        HomeworkSubjectStyle.color(for: sample.subject)
    }

    var body: some View {
        HStack(spacing: 9) {
            // Left Subject Color Spine
            Capsule()
                .fill(subjectColor.opacity(0.85))
                .frame(width: 3.5, height: 24)

            // Tactile Check Circle (dedicated completion hit target to prevent accidental taps)
            Button {
                onComplete()
            } label: {
                ZStack {
                    Circle()
                        .fill(isCheckHovered ? subjectColor.opacity(0.20) : Color.white.opacity(0.32))
                        .frame(width: 22, height: 22)
                        .overlay(
                            Circle().stroke(
                                isCheckHovered ? subjectColor : subjectColor.opacity(0.55),
                                lineWidth: 1.5
                            )
                        )

                    Image(systemName: "checkmark")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(subjectColor)
                        .opacity(isCheckHovered ? 1.0 : 0.0)
                        .scaleEffect(isCheckHovered ? 1.0 : 0.65)
                }
                .frame(width: 30, height: 34)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { hovering in
                withAnimation(.easeOut(duration: 0.14)) {
                    isCheckHovered = hovering
                }
            }
            .help("勾选完成「\(sample.body)」")
            .accessibilityLabel("完成 \(sample.title)")

            // Body Content — tap to launch dark immersive focus for this exact task
            Button {
                if canStartFocus {
                    onStartFocus()
                }
            } label: {
                HStack(spacing: 6) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(sample.subject)
                            .font(.system(size: 9.5, weight: .bold, design: .rounded))
                            .foregroundStyle(subjectColor)
                            .padding(.horizontal, 5.5)
                            .padding(.vertical, 1)
                            .background(subjectColor.opacity(0.13), in: Capsule())

                        Text(sample.body)
                            .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                            .foregroundStyle(ink)
                            .lineLimit(2)
                            .minimumScaleFactor(0.9)
                            .truncationMode(.tail)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    if canStartFocus {
                        Image(systemName: "moon.stars.fill")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(ink.opacity(isHovered ? 0.72 : 0.22))
                            .frame(width: 24, height: 24)
                            .background(
                                Color.white.opacity(isHovered ? 0.42 : 0.0),
                                in: Circle()
                            )
                            .animation(.easeOut(duration: 0.16), value: isHovered)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(canStartFocus ? "点击以「\(sample.focusGoalTitle)」开启沉浸专注" : sample.title)
        }
        .padding(.leading, 9)
        .padding(.trailing, 10)
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .xiaoyaLiquidGlass(in: RoundedRectangle(cornerRadius: 15, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .stroke(
                    isHovered ? subjectColor.opacity(0.38) : Color.white.opacity(0.32),
                    lineWidth: isHovered ? 1.15 : 0.8
                )
        )
        .shadow(color: .black.opacity(isHovered ? 0.14 : 0.08), radius: isHovered ? 9 : 5, y: 2.5)
        .scaleEffect(isHovered ? 1.012 : 1.0)
        .animation(.easeOut(duration: 0.16), value: isHovered)
    }
}

// MARK: - Subtle Star Sparkle Burst on Block Clear

private struct HomeworkSparkleBurst: View {
    let color: Color
    @State private var expanded = false

    var body: some View {
        ZStack {
            ForEach(0..<7, id: \.self) { index in
                let angle = (Double(index) / 7.0) * 2.0 * .pi - .pi * 0.5
                let dist: CGFloat = expanded ? 44 : 6
                let dx = CGFloat(cos(angle)) * dist
                let dy = CGFloat(sin(angle)) * dist * 0.72
                Image(systemName: index % 2 == 0 ? "sparkle" : "star.fill")
                    .font(.system(size: index % 2 == 0 ? 11 : 8, weight: .bold))
                    .foregroundStyle(color.opacity(expanded ? 0 : 0.92))
                    .offset(x: dx, y: dy)
                    .scaleEffect(expanded ? 0.5 : 1.1)
            }
        }
        .onAppear {
            withAnimation(.easeOut(duration: 0.55)) {
                expanded = true
            }
        }
    }
}
