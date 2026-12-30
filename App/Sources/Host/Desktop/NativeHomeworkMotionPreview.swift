import AppKit
import SwiftUI
import XiaoyaCore
import XiaoyaPlatform

// MARK: - Homework Block Tower State (Shared by Dev Preview & Live Family Homework)

struct HomeworkMotionPreviewState {
    struct Sample: Identifiable, Equatable, Sendable {
        let id: String
        let subject: String
        let body: String
        let estimatedMinutes: Int
        let actualMinutes: Int
        let planKind: PlatformHomeworkPlanKind
        let weekSlot: Int?
        let weekTotalSlots: Int?
        let deferredFromDate: String?
        let deferCount: Int
        let canDefer: Bool
        let actionKind: PlatformHomeworkActionKind

        var requiresPractice: Bool {
            id.hasPrefix("dictation-plan-") || id.hasPrefix("reading-plan-")
                || id.hasPrefix("english-plan-") || id.hasPrefix("handwriting-check-")
        }

        var isChineseDictation: Bool {
            actionKind == .chineseDictation || id.hasPrefix("dictation-plan-")
        }

        var isChineseReading: Bool {
            actionKind == .chineseReading || id.hasPrefix("reading-plan-")
        }

        var isEnglishStudy: Bool {
            actionKind == .englishStudy || id.hasPrefix("english-plan-")
        }

        var subjectGroup: HomeworkSubjectGroup {
            HomeworkSubjectGroup.group(for: subject)
        }

        var title: String {
            subject.isEmpty ? body : "\(subject) · \(body)"
        }

        var focusGoalTitle: String {
            let trimmedBody = body.trimmingCharacters(in: .whitespacesAndNewlines)
            return String(trimmedBody.prefix(16))
        }

        init(
            id: String,
            subject: String,
            body: String,
            estimatedMinutes: Int = 20,
            actualMinutes: Int = 0,
            planKind: PlatformHomeworkPlanKind = .once,
            weekSlot: Int? = nil,
            weekTotalSlots: Int? = nil,
            deferredFromDate: String? = nil,
            deferCount: Int = 0,
            canDefer: Bool = true,
            actionKind: PlatformHomeworkActionKind = .focus
        ) {
            self.id = id
            self.subject = subject
            self.body = body
            self.estimatedMinutes = min(180, max(5, estimatedMinutes))
            self.actualMinutes = max(0, actualMinutes)
            self.planKind = planKind
            self.weekSlot = weekSlot
            self.weekTotalSlots = weekTotalSlots
            self.deferredFromDate = deferredFromDate
            self.deferCount = max(0, deferCount)
            self.canDefer = canDefer
            self.actionKind = actionKind
        }

        init(
            id: String,
            title: String,
            estimatedMinutes: Int = 20,
            actualMinutes: Int = 0,
            planKind: PlatformHomeworkPlanKind = .once,
            weekSlot: Int? = nil,
            weekTotalSlots: Int? = nil,
            deferredFromDate: String? = nil,
            deferCount: Int = 0,
            canDefer: Bool = true,
            actionKind: PlatformHomeworkActionKind = .focus
        ) {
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
            self.estimatedMinutes = min(180, max(5, estimatedMinutes))
            self.actualMinutes = max(0, actualMinutes)
            self.planKind = planKind
            self.weekSlot = weekSlot
            self.weekTotalSlots = weekTotalSlots
            self.deferredFromDate = deferredFromDate
            self.deferCount = max(0, deferCount)
            self.canDefer = canDefer
            self.actionKind = actionKind
        }
    }

    private static let presetSamples: [(String, String, Int)] = [
        ("语文", "抄写词语两遍", 20),
        ("数学", "口算 20 题", 15),
        ("英语", "跟读课文两遍", 15),
        ("阅读", "自由阅读课外书", 30),
        ("语文", "背诵古诗一首", 15),
        ("数学", "练习册第 16 页", 30),
        ("科学", "记录植物发芽变化", 20),
        ("其他", "整理明日书包", 10),
    ]

    private(set) var samples: [Sample] = []
    private(set) var completedSamples: [Sample] = []
    private(set) var latestInsertedID: String?
    private(set) var pendingUndo: HomeworkUndoBanner?
    private var lastRemoved: (sample: Sample, index: Int)?
    private var nextTitleIndex = 0

    mutating func addSample() {
        if samples.isEmpty && pendingUndo == nil {
            completedSamples.removeAll()
        }
        let (subj, body, mins) = Self.presetSamples[nextTitleIndex]
        let sample = Sample(id: UUID().uuidString, subject: subj, body: body, estimatedMinutes: mins)
        nextTitleIndex = (nextTitleIndex + 1) % Self.presetSamples.count
        samples.insert(sample, at: 0)
        latestInsertedID = sample.id
    }

    mutating func complete(_ sample: Sample) {
        guard let idx = samples.firstIndex(of: sample) else { return }
        samples.remove(at: idx)
        completedSamples.removeAll { $0.id == sample.id }
        completedSamples.append(sample)
        lastRemoved = (sample, idx)
        pendingUndo = HomeworkUndoBanner(id: sample.id, title: sample.body, remainingCount: samples.count)
    }

    mutating func undoLastComplete() {
        guard let removed = lastRemoved else { return }
        let safeIdx = min(removed.index, samples.count)
        samples.insert(removed.sample, at: safeIdx)
        completedSamples.removeAll { $0.id == removed.sample.id }
        latestInsertedID = removed.sample.id
        lastRemoved = nil
        pendingUndo = nil
    }

    mutating func update(id: String, title: String, subject: String, estimatedMinutes: Int) {
        guard let idx = samples.firstIndex(where: { $0.id == id }) else { return }
        let existing = samples[idx]
        let cleanTitle = String(title.trimmingCharacters(in: .whitespacesAndNewlines).unicodeScalars.prefix(120))
        guard !cleanTitle.isEmpty else { return }
        samples[idx] = Sample(
            id: existing.id,
            subject: subject,
            body: cleanTitle,
            estimatedMinutes: estimatedMinutes,
            actualMinutes: existing.actualMinutes,
            planKind: existing.planKind,
            weekSlot: existing.weekSlot,
            weekTotalSlots: existing.weekTotalSlots,
            deferCount: existing.deferCount,
            canDefer: existing.canDefer,
            actionKind: existing.actionKind
        )
    }

    mutating func dismissUndo(id: String) {
        if pendingUndo?.id == id {
            pendingUndo = nil
            lastRemoved = nil
        }
    }
}

// MARK: - Hape-Style Lacquered Painted-Wood Block Palette

enum HomeworkSubjectStyle {
    struct WoodPalette: Sendable {
        let topLight: Color
        let topDark: Color
        let sideEdge: Color
        let grainColor: Color
        let accentInk: Color
        let titleInk: Color
        let badgeBg: Color
    }

    static func woodPalette(for subject: String) -> WoodPalette {
        switch subject {
        case "语文":
            // Warm apricot-terracotta painted wood (暖橘木)
            return WoodPalette(
                topLight: Color(red: 0.96, green: 0.76, blue: 0.55),
                topDark: Color(red: 0.91, green: 0.65, blue: 0.41),
                sideEdge: Color(red: 0.71, green: 0.43, blue: 0.21),
                grainColor: Color(red: 0.62, green: 0.34, blue: 0.14),
                accentInk: Color(red: 0.58, green: 0.27, blue: 0.09),
                titleInk: Color(red: 0.18, green: 0.10, blue: 0.04),
                badgeBg: Color(red: 0.88, green: 0.46, blue: 0.22).opacity(0.18)
            )
        case "数学":
            // Sea-salt cerulean painted wood (海盐蓝木)
            return WoodPalette(
                topLight: Color(red: 0.63, green: 0.80, blue: 0.93),
                topDark: Color(red: 0.50, green: 0.71, blue: 0.87),
                sideEdge: Color(red: 0.29, green: 0.49, blue: 0.66),
                grainColor: Color(red: 0.22, green: 0.41, blue: 0.58),
                accentInk: Color(red: 0.11, green: 0.32, blue: 0.52),
                titleInk: Color(red: 0.07, green: 0.15, blue: 0.23),
                badgeBg: Color(red: 0.16, green: 0.50, blue: 0.82).opacity(0.17)
            )
        case "英语":
            // Wisteria lavender painted wood (柔紫藤木)
            return WoodPalette(
                topLight: Color(red: 0.78, green: 0.72, blue: 0.93),
                topDark: Color(red: 0.68, green: 0.60, blue: 0.87),
                sideEdge: Color(red: 0.45, green: 0.37, blue: 0.67),
                grainColor: Color(red: 0.37, green: 0.29, blue: 0.59),
                accentInk: Color(red: 0.30, green: 0.21, blue: 0.55),
                titleInk: Color(red: 0.13, green: 0.08, blue: 0.23),
                badgeBg: Color(red: 0.48, green: 0.37, blue: 0.78).opacity(0.17)
            )
        case "阅读":
            // Forest sage painted wood (森林绿木)
            return WoodPalette(
                topLight: Color(red: 0.60, green: 0.84, blue: 0.70),
                topDark: Color(red: 0.47, green: 0.75, blue: 0.60),
                sideEdge: Color(red: 0.26, green: 0.53, blue: 0.39),
                grainColor: Color(red: 0.19, green: 0.45, blue: 0.31),
                accentInk: Color(red: 0.09, green: 0.38, blue: 0.24),
                titleInk: Color(red: 0.06, green: 0.18, blue: 0.12),
                badgeBg: Color(red: 0.13, green: 0.58, blue: 0.42).opacity(0.17)
            )
        case "科学":
            // Celadon turquoise painted wood (青瓷木)
            return WoodPalette(
                topLight: Color(red: 0.57, green: 0.83, blue: 0.85),
                topDark: Color(red: 0.44, green: 0.75, blue: 0.78),
                sideEdge: Color(red: 0.24, green: 0.53, blue: 0.56),
                grainColor: Color(red: 0.18, green: 0.45, blue: 0.48),
                accentInk: Color(red: 0.08, green: 0.37, blue: 0.41),
                titleInk: Color(red: 0.05, green: 0.17, blue: 0.19),
                badgeBg: Color(red: 0.11, green: 0.57, blue: 0.64).opacity(0.17)
            )
        default:
            // Warm malt-honey maple wood (麦芽黄木)
            return WoodPalette(
                topLight: Color(red: 0.96, green: 0.85, blue: 0.54),
                topDark: Color(red: 0.90, green: 0.75, blue: 0.39),
                sideEdge: Color(red: 0.70, green: 0.54, blue: 0.19),
                grainColor: Color(red: 0.60, green: 0.44, blue: 0.12),
                accentInk: Color(red: 0.52, green: 0.36, blue: 0.06),
                titleInk: Color(red: 0.19, green: 0.13, blue: 0.03),
                badgeBg: Color(red: 0.76, green: 0.58, blue: 0.16).opacity(0.18)
            )
        }
    }

    static func color(for subject: String) -> Color {
        woodPalette(for: subject).accentInk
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

    /// Deterministic gentle organic tilt (±1.05 deg) & horizontal offset (±2.4 pt) so stacked blocks
    /// look naturally placed by hand rather than flat computer list rows.
    static func organicTilt(for id: String) -> Double {
        let hash = stableHash(id)
        let normalized = Double(hash % 210) / 100.0 - 1.05 // -1.05 ... +1.05 deg
        return normalized
    }

    static func organicOffsetX(for id: String) -> CGFloat {
        let hash = stableHash(id + "#x")
        let normalized = CGFloat(hash % 48) / 10.0 - 2.4 // -2.4 ... +2.4 pt
        return normalized
    }

    private static func stableHash(_ value: String) -> UInt64 {
        var h: UInt64 = 14_695_981_039_346_656_037
        for byte in value.utf8 {
            h ^= UInt64(byte)
            h = h &* 1_099_511_628_211
        }
        return h
    }
}

// MARK: - 3D Wooden Homework Block Tower (Match-3 Pop + Staggered Gravity Squash)

struct NativeHomeworkMotionPreview: View {
    private struct BurstEvent: Identifiable {
        let id = UUID()
        let palette: HomeworkSubjectStyle.WoodPalette
        let offsetYFromBottom: CGFloat
        let isGrandFinale: Bool
    }

    private struct StardustOrbEvent: Identifiable {
        let id = UUID()
        let color: Color
        let startYFromBottom: CGFloat
    }

    private struct TowerLayoutMetrics {
        let rowHeight: CGFloat
        let rowSpacing: CGFloat
        let headerHeight: CGFloat
        let headerGap: CGFloat
        let sectionSpacing: CGFloat
        let verticalPadding: CGFloat

        var stepHeight: CGFloat { rowHeight + rowSpacing }

        func blockCenterYFromTop(
            for sampleID: String,
            in sections: [(group: HomeworkSubjectGroup, samples: [HomeworkMotionPreviewState.Sample])],
            scrollTop: CGFloat
        ) -> CGFloat? {
            var y: CGFloat = verticalPadding
            for (sectionIndex, section) in sections.enumerated() {
                if sectionIndex > 0 {
                    y += sectionSpacing
                }
                y += headerHeight + headerGap
                if let rowIndex = section.samples.firstIndex(where: { $0.id == sampleID }) {
                    return y + CGFloat(rowIndex) * stepHeight + stepHeight * 0.5 - scrollTop
                }
                let count = section.samples.count
                y += CGFloat(count) * rowHeight + CGFloat(max(0, count - 1)) * rowSpacing
            }
            return nil
        }
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let samples: [HomeworkMotionPreviewState.Sample]
    let latestInsertedID: String?
    let pendingUndo: HomeworkUndoBanner?
    let accent: Color
    let ink: Color
    let tensionStatus: HomeworkDeadlineTensionStatus
    let rolloverPrompt: PlatformHomeworkRolloverPrompt?
    let lastRollover: PlatformHomeworkRolloverRecord?
    let isApplyingRollover: Bool
    let onComplete: (HomeworkMotionPreviewState.Sample) -> Void
    let onUndo: (() -> Void)?
    let onStartFocus: ((HomeworkMotionPreviewState.Sample) -> Void)?
    let onAddHomework: (() -> Void)?
    let onDefer: ((HomeworkMotionPreviewState.Sample) -> Void)?
    let onEdit: ((HomeworkMotionPreviewState.Sample, String, String, Int) async throws -> Void)?
    let onConfirmRollover: (() -> Void)?
    let onDismissRollover: (() -> Void)?
    let onUndoRollover: (() -> Void)?

    @State private var hoveredID: String?
    @State private var editingSample: HomeworkMotionPreviewState.Sample?
    @State private var showingRolloverPreview = false
    @State private var poppingIDs: Set<String> = []
    @State private var completedPendingRemovalIDs: Set<String> = []
    @State private var squashingIDs: Set<String> = []
    @State private var bursts: [BurstEvent] = []
    @State private var stardustOrbs: [StardustOrbEvent] = []
    @State private var scrollTop: CGFloat = 0
    @State private var liveSampleCount: Int
    @State private var showAllClearedBadge = false
    @State private var allClearedTask: Task<Void, Never>?
    @State private var trayImpactTask: Task<Void, Never>?
    @State private var crownBounceTask: Task<Void, Never>?
    @State private var crownBounce = false
    @State private var traySquash = false

    static func towerWidth(for desktopWidth: CGFloat) -> CGFloat {
        min(352, max(324, desktopWidth * 0.255))
    }

    init(
        samples: [HomeworkMotionPreviewState.Sample],
        latestInsertedID: String?,
        pendingUndo: HomeworkUndoBanner? = nil,
        accent: Color,
        ink: Color,
        tensionStatus: HomeworkDeadlineTensionStatus = .relaxed,
        rolloverPrompt: PlatformHomeworkRolloverPrompt? = nil,
        lastRollover: PlatformHomeworkRolloverRecord? = nil,
        isApplyingRollover: Bool = false,
        onComplete: @escaping (HomeworkMotionPreviewState.Sample) -> Void,
        onUndo: (() -> Void)? = nil,
        onStartFocus: ((HomeworkMotionPreviewState.Sample) -> Void)? = nil,
        onAddHomework: (() -> Void)? = nil,
        onDefer: ((HomeworkMotionPreviewState.Sample) -> Void)? = nil,
        onEdit: ((HomeworkMotionPreviewState.Sample, String, String, Int) async throws -> Void)? = nil,
        onConfirmRollover: (() -> Void)? = nil,
        onDismissRollover: (() -> Void)? = nil,
        onUndoRollover: (() -> Void)? = nil
    ) {
        self.samples = samples
        self.latestInsertedID = latestInsertedID
        self.pendingUndo = pendingUndo
        self.accent = accent
        self.ink = ink
        self.tensionStatus = tensionStatus
        self.rolloverPrompt = rolloverPrompt
        self.lastRollover = lastRollover
        self.isApplyingRollover = isApplyingRollover
        self.onComplete = onComplete
        self.onUndo = onUndo
        self.onStartFocus = onStartFocus
        self.onAddHomework = onAddHomework
        self.onDefer = onDefer
        self.onEdit = onEdit
        self.onConfirmRollover = onConfirmRollover
        self.onDismissRollover = onDismissRollover
        self.onUndoRollover = onUndoRollover
        self._liveSampleCount = State(initialValue: samples.count)
    }

    private var groupedSections: [(group: HomeworkSubjectGroup, samples: [HomeworkMotionPreviewState.Sample])] {
        HomeworkSubjectGroup.allCases.compactMap { group in
            let bucket = samples.filter { $0.subjectGroup == group }
            return bucket.isEmpty ? nil : (group, bucket)
        }
    }

    var body: some View {
        GeometryReader { geometry in
            let desktopW = geometry.size.width
            let desktopH = geometry.size.height
            let towerWidth = Self.towerWidth(for: desktopW)
            let rowHeight: CGFloat = 76
            let rowSpacing: CGFloat = 4
            let headerHeight: CGFloat = 24
            let headerGap: CGFloat = 4
            let sectionSpacing: CGFloat = 8
            let layoutMetrics = TowerLayoutMetrics(
                rowHeight: rowHeight,
                rowSpacing: rowSpacing,
                headerHeight: headerHeight,
                headerGap: headerGap,
                sectionSpacing: sectionSpacing,
                verticalPadding: 6
            )
            let sections = groupedSections
            let orderedSamples = sections.flatMap(\.samples)
            let naturalStackHeight: CGFloat = {
                guard !sections.isEmpty else { return 0 }
                let sectionHeights = sections.reduce(CGFloat(0)) { acc, section in
                    let n = section.samples.count
                    let rowsH = CGFloat(n) * rowHeight + CGFloat(max(0, n - 1)) * rowSpacing
                    return acc + headerHeight + headerGap + rowsH
                }
                return sectionHeights + CGFloat(max(0, sections.count - 1)) * sectionSpacing
            }()
            let maxStackHeight = max(220, min(desktopH * 0.80 - 48, desktopH - 240))
            let stackHeight: CGFloat = samples.isEmpty ? 0 : min(naturalStackHeight, maxStackHeight)
            let canScroll = naturalStackHeight > maxStackHeight + 1

            let gravitySpring: Animation = reduceMotion
                ? .easeOut(duration: 0.16)
                : .spring(response: 0.42, dampingFraction: 0.60, blendDuration: 0.08)

            ZStack(alignment: .bottomTrailing) {
                // Main bottom-anchored wooden block tower: crown plaque + 3D stacked blocks + oak desk tray.
                // Undo toast lives in a separate layer below so it NEVER shifts the tower's Y anchor.
                VStack(alignment: .trailing, spacing: 8) {
                    if showAllClearedBadge && samples.isEmpty {
                        allClearedCelebrationPlaque
                            .transition(.opacity.combined(with: .scale(scale: 0.88)).combined(with: .offset(y: 16)))
                    }

                    if let prompt = rolloverPrompt, prompt.needed, onConfirmRollover != nil {
                        rolloverPromptBanner(prompt: prompt, width: towerWidth)
                            .transition(.opacity.combined(with: .offset(y: -8)))
                    } else if let record = lastRollover, record.canUndo, onUndoRollover != nil {
                        rolloverUndoBanner(record: record, width: towerWidth)
                            .transition(.opacity.combined(with: .offset(y: -6)))
                    }

                    if !samples.isEmpty {
                        towerCrownPlaque(samples: samples, width: towerWidth)
                            .transition(.opacity.combined(with: .scale(scale: 0.92, anchor: .bottom)))
                    }

                    if !samples.isEmpty {
                        VStack(spacing: 0) {
                            ScrollViewReader { scroll in
                                ScrollView {
                                    VStack(spacing: sectionSpacing) {
                                        ForEach(sections, id: \.group) { section in
                                            VStack(alignment: .leading, spacing: headerGap) {
                                                subjectGroupHeader(group: section.group, count: section.samples.count)
                                                    .frame(height: headerHeight)

                                                VStack(spacing: rowSpacing) {
                                                    ForEach(section.samples) { sample in
                                                        HomeworkWoodenBlockRow(
                                                            sample: sample,
                                                            height: rowHeight,
                                                            isHovered: hoveredID == sample.id,
                                                            isPopping: poppingIDs.contains(sample.id),
                                                            isSquashing: squashingIDs.contains(sample.id),
                                                            canStartFocus: onStartFocus != nil,
                                                            canEdit: sample.actionKind == .focus && onEdit != nil,
                                                            canDefer: sample.canDefer && onDefer != nil,
                                                            onComplete: {
                                                                triggerBlockComplete(
                                                                    sample,
                                                                    sections: sections,
                                                                    orderedSamples: orderedSamples,
                                                                    metrics: layoutMetrics,
                                                                    visibleHeight: stackHeight
                                                                )
                                                            },
                                                            onStartFocus: {
                                                                onStartFocus?(sample)
                                                            },
                                                            onEdit: {
                                                                editingSample = sample
                                                            },
                                                            onDefer: {
                                                                onDefer?(sample)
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
                                                                        .combined(with: .offset(y: -58)),
                                                                    removal: .opacity
                                                                        .combined(with: .scale(scale: 0.72, anchor: .center))
                                                                )
                                                        )
                                                    }
                                                }
                                            }
                                        }
                                    }
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 6)
                                }
                                .scrollDisabled(!canScroll)
                                .scrollIndicators(.hidden)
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
                            .frame(width: towerWidth + 12, height: stackHeight + 12)

                            woodenTrayBase(width: towerWidth + 16)
                                .scaleEffect(x: traySquash ? 1.022 : 1.0, y: traySquash ? 0.88 : 1.0, anchor: .bottom)
                                .animation(.spring(response: 0.24, dampingFraction: 0.52), value: traySquash)
                                .transition(.opacity.combined(with: .offset(y: 10)))
                        }
                    }
                }
                .animation(gravitySpring, value: samples)
                .animation(.easeInOut(duration: 0.30), value: showAllClearedBadge)
                .padding(.trailing, 18)
                .padding(.bottom, 86)

                // Match-3 pop debris & grand finale particles (live outside `if !samples.isEmpty` so the last pop finishes!)
                ZStack(alignment: .bottom) {
                    ForEach(bursts) { burst in
                        HomeworkBlockPopBurst(
                            palette: burst.palette,
                            isGrandFinale: burst.isGrandFinale
                        )
                        .offset(y: -burst.offsetYFromBottom)
                        .allowsHitTesting(false)
                    }

                    ForEach(stardustOrbs) { orb in
                        FlyingStardustOrb(color: orb.color)
                            .offset(y: -orb.startYFromBottom)
                            .allowsHitTesting(false)
                    }
                }
                .frame(width: towerWidth + 16, height: 1)
                .padding(.trailing, 18)
                .padding(.bottom, 102)
                .allowsHitTesting(false)

                // 3-second Undo capsule docked independently below the wooden tray (zero layout shift)
                if let undo = pendingUndo, let onUndo {
                    undoToastPill(undo: undo, onUndo: onUndo)
                        .padding(.trailing, 20)
                        .padding(.bottom, 38)
                        .transition(.opacity.combined(with: .offset(y: 6)))
                        .animation(.easeInOut(duration: 0.22), value: pendingUndo?.id)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("今日作业积木塔")
        .accessibilityHidden(samples.isEmpty && pendingUndo == nil && !showAllClearedBadge)
        .onAppear {
            liveSampleCount = samples.count
        }
        .onChange(of: samples) { _, newSamples in
            liveSampleCount = newSamples.count
            let activeIDs = Set(newSamples.map(\.id))
            completedPendingRemovalIDs.formIntersection(activeIDs)
        }
        .onChange(of: samples.count) { oldCount, newCount in
            liveSampleCount = newCount
            if newCount > oldCount {
                triggerDropLandingFeedback()
            } else if newCount < oldCount {
                triggerCrownBounce()
                if newCount == 0 {
                    triggerAllClearedCelebration()
                }
            }
            if newCount > 0 {
                allClearedTask?.cancel()
                showAllClearedBadge = false
            }
        }
        .onDisappear {
            allClearedTask?.cancel()
            trayImpactTask?.cancel()
            crownBounceTask?.cancel()
            completedPendingRemovalIDs.removeAll()
        }
        .sheet(item: $editingSample) { sample in
            NativeHomeworkEditorSheet(
                sample: sample,
                accent: accent
            ) { newTitle, newSubject, newMinutes in
                try await onEdit?(sample, newTitle, newSubject, newMinutes)
            }
        }
        .sheet(isPresented: $showingRolloverPreview) {
            if let prompt = rolloverPrompt {
                HomeworkRolloverPreviewSheet(
                    prompt: prompt,
                    isApplying: isApplyingRollover,
                    onConfirm: {
                        showingRolloverPreview = false
                        onConfirmRollover?()
                    },
                    onCancel: {
                        showingRolloverPreview = false
                    }
                )
            }
        }
    }

    private func shortMMDD(_ isoDay: String?) -> String {
        guard let isoDay, isoDay.count >= 10 else { return isoDay ?? "" }
        return String(isoDay.dropFirst(5)).replacingOccurrences(of: "-", with: "/")
    }

    private func rolloverPromptBanner(prompt: PlatformHomeworkRolloverPrompt, width: CGFloat) -> some View {
        let firstShort = shortMMDD(prompt.firstPendingDay)
        return VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 6) {
                Image(systemName: "calendar.badge.clock")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(Color(red: 0.66, green: 0.30, blue: 0.06))
                Text("已叠加 \(prompt.backlogDays) 天")
                    .font(.system(size: 14, weight: .heavy, design: .rounded))
                    .foregroundStyle(Color(red: 0.30, green: 0.16, blue: 0.04))
                if prompt.backlogCapped {
                    Text("已暂停新增")
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .foregroundStyle(Color(red: 0.68, green: 0.24, blue: 0.06))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Color(red: 0.99, green: 0.86, blue: 0.66), in: Capsule())
                }
                Spacer(minLength: 4)
            }

            Text("是否保留 \(firstShort) 的 \(prompt.keepTodayCount) 项今天先做，其余 \(prompt.shiftForwardCount) 项与后续计划自动顺延 \(prompt.shiftDeltaDays) 天？")
                .font(.system(size: 13, weight: .medium, design: .rounded))
                .foregroundStyle(Color(red: 0.34, green: 0.22, blue: 0.10))
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 8) {
                Button {
                    showingRolloverPreview = true
                } label: {
                    Text(isApplyingRollover ? "正在顺延…" : "确认顺延")
                        .font(.system(size: 13.5, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 5)
                        .background(Color(red: 0.78, green: 0.39, blue: 0.10), in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(isApplyingRollover)
                .xiaoyaPointerHover()

                if let onDismissRollover {
                    Button {
                        onDismissRollover()
                    } label: {
                        Text("今天自己补")
                            .font(.system(size: 13, weight: .semibold, design: .rounded))
                            .foregroundStyle(Color(red: 0.42, green: 0.28, blue: 0.14))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Color.white.opacity(0.68), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(isApplyingRollover)
                    .xiaoyaPointerHover()
                }
            }
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 10)
        .frame(width: width, alignment: .leading)
        .background(
            LinearGradient(
                colors: [
                    Color(red: 1.00, green: 0.95, blue: 0.84),
                    Color(red: 0.98, green: 0.89, blue: 0.72),
                ],
                startPoint: .top,
                endPoint: .bottom
            ),
            in: RoundedRectangle(cornerRadius: 15, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .stroke(Color(red: 0.84, green: 0.54, blue: 0.18).opacity(0.62), lineWidth: 1.25)
        )
        .shadow(color: Color(red: 0.34, green: 0.20, blue: 0.05).opacity(0.16), radius: 7, y: 3)
        .frame(maxWidth: width + 12, alignment: .trailing)
    }

    private func rolloverUndoBanner(record: PlatformHomeworkRolloverRecord, width: CGFloat) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "arrow.triangle.2.circlepath.circle.fill")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(Color(red: 0.14, green: 0.54, blue: 0.36))
            Text("后续计划已顺延 \(record.deltaDays) 天")
                .font(.system(size: 13, weight: .bold, design: .rounded))
                .foregroundStyle(Color(red: 0.14, green: 0.32, blue: 0.22))
                .lineLimit(1)
            Spacer(minLength: 4)
            Button {
                onUndoRollover?()
            } label: {
                Text(isApplyingRollover ? "撤销中…" : "撤销顺延")
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .foregroundStyle(Color(red: 0.12, green: 0.46, blue: 0.30))
                    .padding(.horizontal, 9)
                    .padding(.vertical, 3.5)
                    .background(Color.white.opacity(0.82), in: Capsule())
            }
            .buttonStyle(.plain)
            .disabled(isApplyingRollover)
            .xiaoyaPointerHover()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7.5)
        .frame(width: width, alignment: .leading)
        .background(Color(red: 0.90, green: 0.97, blue: 0.93).opacity(0.95), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .stroke(Color(red: 0.28, green: 0.66, blue: 0.46).opacity(0.45), lineWidth: 1.1)
        )
        .shadow(color: Color.black.opacity(0.10), radius: 5, y: 2)
        .frame(maxWidth: width + 12, alignment: .trailing)
    }

    // MARK: - Tower Crown Plaque, Subject Divider & Oak Tray

    private func subjectGroupHeader(group: HomeworkSubjectGroup, count: Int) -> some View {
        let dotColor = HomeworkSubjectStyle.color(for: group.rawValue)
        return HStack(spacing: 6) {
            HStack(spacing: 5) {
                Circle()
                    .fill(dotColor)
                    .frame(width: 7, height: 7)
                Text(group.rawValue)
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .foregroundStyle(Color(red: 0.20, green: 0.16, blue: 0.12))
                Text("\(count) 项")
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(Color(red: 0.34, green: 0.28, blue: 0.22).opacity(0.84))
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 2.5)
            .background(Color(red: 0.98, green: 0.96, blue: 0.92).opacity(0.86), in: Capsule())
            .overlay(
                Capsule()
                    .stroke(Color(red: 0.62, green: 0.50, blue: 0.38).opacity(0.32), lineWidth: 0.8)
            )

            Rectangle()
                .fill(Color(red: 0.96, green: 0.92, blue: 0.86).opacity(0.42))
                .frame(height: 1)
        }
        .padding(.horizontal, 4)
    }

    private func towerCrownPlaque(samples: [HomeworkMotionPreviewState.Sample], width: CGFloat) -> some View {
        let count = samples.count
        let estimate = HomeworkDurationEstimate.estimate(
            workMinutes: samples.reduce(0) { $0 + $1.estimatedMinutes }
        )
        let estimateTooltip = "含每 40 分钟休息 10 分钟，作业 \(estimate.workMinutes) 分 + 休息 \(estimate.restMinutes) 分"

        return VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 7) {
                Image(systemName: "square.stack.3d.up.fill")
                    .font(.system(size: 14.5, weight: .bold))
                    .foregroundStyle(Color(red: 0.56, green: 0.30, blue: 0.10))
                    .scaleEffect(crownBounce ? 1.24 : 1.0)
                    .rotationEffect(.degrees(crownBounce ? -10 : 0))

                Text("今日作业 · \(count) 项")
                    .font(.system(size: 14.5, weight: .heavy, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(Color(red: 0.22, green: 0.14, blue: 0.07))
                    .contentTransition(.numericText())
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)

                Spacer(minLength: 4)

                if let onAddHomework {
                    Button {
                        onAddHomework()
                    } label: {
                        HStack(spacing: 3.5) {
                            Image(systemName: "plus")
                                .font(.system(size: 13, weight: .bold))
                            Text("记作业")
                                .font(.system(size: 13.5, weight: .bold, design: .rounded))
                        }
                        .foregroundStyle(Color(red: 0.22, green: 0.14, blue: 0.07))
                        .padding(.horizontal, 8.5)
                        .padding(.vertical, 3.5)
                        .background(Color.white.opacity(0.58), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .xiaoyaPointerHover()
                    .fixedSize()
                    .help("语音或键盘追加今日作业 (⌘J)")
                }
            }

            HStack(spacing: 6) {
                HStack(spacing: 5) {
                    Image(systemName: "clock")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color(red: 0.52, green: 0.30, blue: 0.12))

                    Text("预计 \(estimate.formattedChineseDuration)")
                        .font(.system(size: 13.5, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(Color(red: 0.34, green: 0.20, blue: 0.08))
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)

                    if estimate.restMinutes > 0 {
                        Text("· 含休息 \(estimate.restMinutes) 分")
                            .font(.system(size: 13, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(Color(red: 0.44, green: 0.28, blue: 0.14).opacity(0.84))
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                    }
                }
                .help(estimateTooltip)

                if tensionStatus.shouldAlertUrgent {
                    Spacer(minLength: 4)
                    HStack(spacing: 3.5) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 13, weight: .bold))
                        Text("时间紧张")
                            .font(.system(size: 13, weight: .bold, design: .rounded))
                    }
                    .foregroundStyle(Color(red: 0.64, green: 0.25, blue: 0.04))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2.5)
                    .background(Color(red: 0.99, green: 0.82, blue: 0.52).opacity(0.92), in: Capsule())
                    .overlay(
                        Capsule()
                            .stroke(Color(red: 0.84, green: 0.46, blue: 0.10).opacity(0.65), lineWidth: 1.0)
                    )
                    .fixedSize()
                }
            }
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 8.5)
        .frame(width: width, alignment: .leading)
        .background(
            LinearGradient(
                colors: [
                    Color(red: 0.94, green: 0.85, blue: 0.72),
                    Color(red: 0.87, green: 0.75, blue: 0.59),
                ],
                startPoint: .top,
                endPoint: .bottom
            ),
            in: RoundedRectangle(cornerRadius: 16, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(
                    tensionStatus.shouldAlertUrgent
                        ? Color(red: 0.86, green: 0.48, blue: 0.12).opacity(0.75)
                        : Color(red: 0.62, green: 0.45, blue: 0.28).opacity(0.60),
                    lineWidth: tensionStatus.shouldAlertUrgent ? 1.5 : 1.2
                )
        )
        .shadow(color: Color(red: 0.22, green: 0.13, blue: 0.05).opacity(0.18), radius: 7, y: 3)
        .frame(maxWidth: width + 12, alignment: .trailing)
        .animation(.spring(response: 0.30, dampingFraction: 0.52), value: crownBounce)
    }

    private func woodenTrayBase(width: CGFloat) -> some View {
        ZStack(alignment: .bottom) {
            // Soft contact shadow grounding the oak tray on the desktop
            Capsule()
                .fill(Color.black.opacity(0.22))
                .frame(width: width - 14, height: 8)
                .blur(radius: 5)
                .offset(y: 4)

            // 3D beveled solid oak tray
            VStack(spacing: 0) {
                // Top recessed rim catching the bottom wooden block
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [
                                Color(red: 0.84, green: 0.72, blue: 0.58),
                                Color(red: 0.76, green: 0.62, blue: 0.47),
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .frame(width: width, height: 8)
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .stroke(Color.white.opacity(0.35), lineWidth: 0.8)
                    )

                // Thick darker wood front face
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [
                                Color(red: 0.65, green: 0.50, blue: 0.36),
                                Color(red: 0.54, green: 0.40, blue: 0.28),
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .frame(width: width - 6, height: 9)
                    .offset(y: -2)
            }
        }
        .frame(width: width, height: 17)
    }

    private func undoToastPill(undo: HomeworkUndoBanner, onUndo: @escaping () -> Void) -> some View {
        HStack(spacing: 9) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Color(red: 0.13, green: 0.60, blue: 0.43))

            Text(HomeworkPraiseCatalog.singleItemUndoBannerTitle(title: undo.title, remainingCount: undo.remainingCount))
                .font(.system(size: 14, weight: .semibold, design: .rounded))
                .foregroundStyle(Color(red: 0.18, green: 0.16, blue: 0.14))
                .lineLimit(2)
                .truncationMode(.tail)
                .frame(maxWidth: 270, alignment: .leading)

            Button {
                onUndo()
            } label: {
                Text("撤销")
                    .font(.system(size: 14.5, weight: .bold, design: .rounded))
                    .foregroundStyle(XiaoyaAccentContrast(accent).onMaterial)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 3.5)
                    .background(accent.opacity(0.14), in: Capsule())
            }
            .buttonStyle(.plain)
            .xiaoyaPointerHover()
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 7.5)
        .background(Color(red: 0.99, green: 0.97, blue: 0.94).opacity(0.96), in: Capsule())
        .overlay(
            Capsule().stroke(Color(red: 0.76, green: 0.68, blue: 0.58).opacity(0.45), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.14), radius: 10, y: 4)
    }

    private var allClearedCelebrationPlaque: some View {
        HStack(spacing: 8) {
            Image(systemName: "sparkles")
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(Color(red: 0.90, green: 0.58, blue: 0.10))
            Text(pendingUndo != nil ? "全部清空！3 秒后揭晓今日惊喜…" : "今日作业全部清空！")
                .font(.system(size: 16, weight: .heavy, design: .rounded))
                .foregroundStyle(Color(red: 0.20, green: 0.16, blue: 0.12))
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 11)
        .background(
            LinearGradient(
                colors: [
                    Color(red: 1.00, green: 0.97, blue: 0.89),
                    Color(red: 0.98, green: 0.92, blue: 0.78),
                ],
                startPoint: .top,
                endPoint: .bottom
            ),
            in: Capsule()
        )
        .overlay(
            Capsule().stroke(Color(red: 0.88, green: 0.66, blue: 0.24).opacity(0.65), lineWidth: 1.4)
        )
        .shadow(color: Color(red: 0.65, green: 0.44, blue: 0.08).opacity(0.22), radius: 14, y: 5)
    }

    // MARK: - Match-3 Pop, Gravity Squash & Sound/Dabing Orchestration

    private func triggerBlockComplete(
        _ sample: HomeworkMotionPreviewState.Sample,
        sections: [(group: HomeworkSubjectGroup, samples: [HomeworkMotionPreviewState.Sample])],
        orderedSamples: [HomeworkMotionPreviewState.Sample],
        metrics: TowerLayoutMetrics,
        visibleHeight: CGFloat
    ) {
        guard !poppingIDs.contains(sample.id), !completedPendingRemovalIDs.contains(sample.id) else { return }

        let currentIndex = orderedSamples.firstIndex(of: sample)
        let aboveIDs: [String] = {
            guard let idx = currentIndex, idx > 0 else { return [] }
            // Ordered from bottom-most above block upward so gravity landing ripples up the tower.
            return orderedSamples[0..<idx].reversed().map(\.id)
        }()

        let palette = HomeworkSubjectStyle.woodPalette(for: sample.subject)
        let fromBottom: CGFloat = {
            guard let yFromTop = metrics.blockCenterYFromTop(
                for: sample.id,
                in: sections,
                scrollTop: scrollTop
            ) else { return 48 }
            let viewportHeight = visibleHeight + metrics.verticalPadding * 2
            return max(34, min(viewportHeight, viewportHeight - yFromTop))
        }()

        if reduceMotion {
            completedPendingRemovalIDs.insert(sample.id)
            HomeworkBlockSoundPlayer.shared.play(.clear)
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .default)
            onComplete(sample)
            return
        }

        // Stage 1 (0 -> 110ms): Flash white + compress anticipation ("蓄力嘭！")
        poppingIDs.insert(sample.id)
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .default)

        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(110))
            poppingIDs.remove(sample.id)
            completedPendingRemovalIDs.insert(sample.id)

            // Re-evaluate live count so rapid double-taps on the final two blocks still trigger the grand finale.
            let isLastBlockNow = (liveSampleCount - completedPendingRemovalIDs.count) <= 0 || liveSampleCount <= 1

            // Stage 2 (110ms): Pop burst + stardust flight + crisp match-3 sound (XP & praise wait for 3s undo confirm)
            HomeworkBlockSoundPlayer.shared.play(.clear)

            let burst = BurstEvent(
                palette: palette,
                offsetYFromBottom: fromBottom,
                isGrandFinale: isLastBlockNow
            )
            bursts.append(burst)
            let burstId = burst.id
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(isLastBlockNow ? 1100 : 780))
                bursts.removeAll { $0.id == burstId }
            }

            let orb = StardustOrbEvent(
                color: Color(red: 0.96, green: 0.72, blue: 0.16),
                startYFromBottom: fromBottom
            )
            stardustOrbs.append(orb)
            let orbId = orb.id
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(760))
                stardustOrbs.removeAll { $0.id == orbId }
            }

            onComplete(sample)

            // Stage 3: Staggered gravity-landing squash & stretch for every block falling from above
            if !aboveIDs.isEmpty {
                triggerTrayImpact(afterMilliseconds: 185)
                for (waveIndex, blockID) in aboveIDs.enumerated() {
                    let impactDelayMs = 155 + waveIndex * 48
                    Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(impactDelayMs))
                        squashingIDs.insert(blockID)
                        if waveIndex == 0 {
                            HomeworkBlockSoundPlayer.shared.play(.drop)
                        }
                        try? await Task.sleep(for: .milliseconds(160))
                        squashingIDs.remove(blockID)
                    }
                }
            }
        }
    }

    private func triggerDropLandingFeedback() {
        HomeworkBlockSoundPlayer.shared.play(.drop)
        if !reduceMotion {
            triggerTrayImpact(afterMilliseconds: 140)
            triggerCrownBounce()
        }
    }

    private func triggerTrayImpact(afterMilliseconds delayMs: Int) {
        trayImpactTask?.cancel()
        trayImpactTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(delayMs))
            guard !Task.isCancelled else { return }
            traySquash = true
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled else { return }
            traySquash = false
        }
    }

    private func triggerCrownBounce() {
        guard !reduceMotion else { return }
        crownBounceTask?.cancel()
        crownBounce = true
        crownBounceTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(260))
            guard !Task.isCancelled else { return }
            crownBounce = false
        }
    }

    private func triggerAllClearedCelebration() {
        allClearedTask?.cancel()
        showAllClearedBadge = true
        NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .default)
        allClearedTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(3200))
            guard !Task.isCancelled else { return }
            showAllClearedBadge = false
        }
    }
}

// MARK: - Single 3D Tactile Wooden Homework Block

private struct HomeworkWoodenBlockRow: View {
    let sample: HomeworkMotionPreviewState.Sample
    let height: CGFloat
    let isHovered: Bool
    let isPopping: Bool
    let isSquashing: Bool
    let canStartFocus: Bool
    let canEdit: Bool
    let canDefer: Bool
    let onComplete: () -> Void
    let onStartFocus: () -> Void
    let onEdit: () -> Void
    let onDefer: () -> Void

    @State private var isCheckHovered = false

    private var hasMetadataBadges: Bool {
        (sample.planKind == .weekly && sample.weekSlot != nil && sample.weekTotalSlots != nil)
            || sample.actualMinutes > 0
            || sample.deferCount > 0
    }

    private var palette: HomeworkSubjectStyle.WoodPalette {
        HomeworkSubjectStyle.woodPalette(for: sample.subject)
    }

    private var tiltAngle: Double {
        (isHovered || isPopping) ? 0 : HomeworkSubjectStyle.organicTilt(for: sample.id)
    }

    private var horizontalJitter: CGFloat {
        (isHovered || isPopping) ? 0 : HomeworkSubjectStyle.organicOffsetX(for: sample.id)
    }

    private let extrusionDepth: CGFloat = 12
    private let cornerRadius: CGFloat = 14

    var body: some View {
        let faceHeight = max(56, height - extrusionDepth)

        ZStack(alignment: .top) {
            // 3D Thick Solid Wood Bottom Slab Extrusion (12pt chunky toy-block edge with subtle grain)
            ZStack {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [
                                palette.sideEdge,
                                palette.grainColor.opacity(0.92),
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )

                // Subtle vertical end-grain lines along the thick wooden bottom edge
                Canvas { context, size in
                    var ticks = Path()
                    var x: CGFloat = 18
                    while x < size.width - 14 {
                        ticks.move(to: CGPoint(x: x, y: size.height - extrusionDepth + 1))
                        ticks.addLine(to: CGPoint(x: x + 2, y: size.height - 2))
                        x += 22
                    }
                    context.stroke(ticks, with: .color(Color.black.opacity(0.10)), lineWidth: 1.0)
                }
                .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                .allowsHitTesting(false)

                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(Color.black.opacity(0.14), lineWidth: 0.9)
            }
            .frame(height: faceHeight)
            .offset(y: extrusionDepth)
            .shadow(
                color: Color(red: 0.16, green: 0.10, blue: 0.04).opacity(isHovered ? 0.30 : 0.22),
                radius: isHovered ? 10 : 5,
                y: isHovered ? 6 : 3
            )

            // Main Top Lacquered Wooden Block Face (rich painted timber + visible organic wood grain + satin sheen)
            ZStack {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [palette.topLight, palette.topDark],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )

                // Authentic flowing wood grain fibers & fine timber pores bleeding through warm wood lacquer
                Canvas { context, size in
                    var primaryGrain = Path()
                    let bands: [(CGFloat, CGFloat, CGFloat)] = [
                        (0.18, 3.2, -2.6),
                        (0.36, -2.8, 3.4),
                        (0.54, 4.0, -3.2),
                        (0.72, -2.5, 2.8),
                        (0.88, 2.2, -1.8),
                    ]
                    for (ratio, c1, c2) in bands {
                        let y = size.height * ratio
                        primaryGrain.move(to: CGPoint(x: 4, y: y))
                        primaryGrain.addCurve(
                            to: CGPoint(x: size.width - 4, y: y + (c1 > 0 ? 1.5 : -1.5)),
                            control1: CGPoint(x: size.width * 0.33, y: y + c1),
                            control2: CGPoint(x: size.width * 0.67, y: y + c2)
                        )
                    }
                    context.stroke(
                        primaryGrain,
                        with: .color(palette.grainColor.opacity(0.20)),
                        lineWidth: 1.35
                    )

                    // Fine lighter wood highlights between fibers
                    var highlightGrain = Path()
                    for ratio in [0.27, 0.63] as [CGFloat] {
                        let y = size.height * ratio
                        highlightGrain.move(to: CGPoint(x: 10, y: y))
                        highlightGrain.addQuadCurve(
                            to: CGPoint(x: size.width - 10, y: y - 1.5),
                            control: CGPoint(x: size.width * 0.5, y: y + 2.4)
                        )
                    }
                    context.stroke(
                        highlightGrain,
                        with: .color(Color.white.opacity(0.24)),
                        lineWidth: 1.0
                    )

                    // Subtle diagonal satin lacquer sheen (blends tactile wood with crisp clean finish)
                    let sheenRect = CGRect(x: 0, y: 0, width: size.width, height: size.height * 0.48)
                    context.fill(
                        Path(sheenRect),
                        with: .linearGradient(
                            Gradient(colors: [Color.white.opacity(0.22), Color.white.opacity(0.0)]),
                            startPoint: CGPoint(x: 0, y: 0),
                            endPoint: CGPoint(x: 0, y: size.height * 0.48)
                        )
                    )
                }
                .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                .allowsHitTesting(false)

                // Chamfered wooden bevel border
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(0.62),
                                palette.grainColor.opacity(0.36),
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: isHovered ? 1.6 : 1.25
                    )

                // Pure Content-Only Block Contents (No subject badge — clean bold text directly on painted wood)
                HStack(spacing: 10) {
                    // Left Carved Wooden Stamp Check Socket (generous 40x44 hit target)
                    Button {
                        if sample.requiresPractice { onStartFocus() } else { onComplete() }
                    } label: {
                        ZStack {
                            Circle()
                                .fill(
                                    isPopping
                                        ? palette.titleInk
                                        : (isCheckHovered
                                            ? Color.white.opacity(0.92)
                                            : Color.white.opacity(0.68))
                                )
                                .frame(width: 34, height: 34)
                                .overlay(
                                    Circle().stroke(
                                        (isCheckHovered || isPopping)
                                            ? palette.titleInk
                                            : palette.grainColor.opacity(0.62),
                                        lineWidth: (isCheckHovered || isPopping) ? 2.2 : 1.7
                                    )
                                )
                                .shadow(color: palette.grainColor.opacity(0.28), radius: 1.5, y: 1)

                            Image(systemName: sample.requiresPractice ? "book.fill" : "checkmark")
                                .font(.system(size: 16.5, weight: .heavy))
                                .foregroundStyle(isPopping ? .white : palette.titleInk)
                                .opacity((isCheckHovered || isPopping) ? 1.0 : 0.26)
                                .scaleEffect((isCheckHovered || isPopping) ? 1.0 : 0.72)
                        }
                        .frame(width: 40, height: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .xiaoyaPointerHover()
                    .onHover { hovering in
                        withAnimation(.easeOut(duration: 0.14)) {
                            isCheckHovered = hovering
                        }
                    }
                    .disabled(sample.requiresPractice && !canStartFocus)
                    .help(sample.requiresPractice ? "完成练习后自动勾选，线下完成请家长在作业管理中确认" : "点一下消掉「\(sample.body)」")
                    .accessibilityLabel(sample.requiresPractice ? "进入练习 \(sample.body)" : "完成 \(sample.body)")

                    // Center Content (never narrows or crushes on hover)
                    Button {
                        if canStartFocus {
                            onStartFocus()
                        }
                    } label: {
                        VStack(alignment: .leading, spacing: 2.5) {
                            Text(sample.body)
                                .font(.system(size: hasMetadataBadges ? 16.5 : 18, weight: .heavy, design: .rounded))
                                .foregroundStyle(palette.titleInk)
                                .lineLimit(hasMetadataBadges ? 1 : 2)
                                .minimumScaleFactor(0.84)
                                .truncationMode(.tail)
                                .multilineTextAlignment(.leading)
                                .shadow(color: Color.white.opacity(0.32), radius: 0.5, y: 0.8)

                            if hasMetadataBadges {
                                HStack(spacing: 5) {
                                    if sample.planKind == .weekly,
                                       let slot = sample.weekSlot,
                                       let total = sample.weekTotalSlots {
                                        blockMetaBadge("周 \(slot)/\(total)")
                                    }
                                    if sample.actualMinutes > 0 {
                                        blockMetaBadge("已专注 \(sample.actualMinutes)分")
                                    }
                                    if sample.deferCount > 0 {
                                        if let orig = sample.deferredFromDate, orig.count >= 10 {
                                            let mmdd = String(orig.dropFirst(5)).replacingOccurrences(of: "-", with: "/")
                                            blockMetaBadge("\(mmdd) · 延\(sample.deferCount)天")
                                        } else {
                                            blockMetaBadge("延\(sample.deferCount)天")
                                        }
                                    }
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .xiaoyaPointerHover()
                    .help(canStartFocus ? (sample.isChineseReading ? "点击进入语文今日阅读（约 \(sample.estimatedMinutes) 分钟）" : (sample.isChineseDictation ? "点击进入语文今日默写（约 \(sample.estimatedMinutes) 分钟）" : (sample.isEnglishStudy ? "点击进入小芽英语今日学习（约 \(sample.estimatedMinutes) 分钟）" : "点击立即以「\(sample.focusGoalTitle)」开启 \(sample.estimatedMinutes) 分钟专注"))) : sample.body)

                    // Stationary Right Action Column: ▶ XX分 stays 100% stationary horizontally & vertically on hover;
                    // "明天" fades in cleanly below it without shifting ▶ XX分 or crushing title/badges.
                    if canStartFocus || canDefer {
                        VStack(alignment: .trailing, spacing: 4) {
                            if canStartFocus {
                                Button {
                                    onStartFocus()
                                } label: {
                                    HStack(spacing: 4) {
                                        Image(systemName: sample.isChineseReading ? "book.fill" : (sample.isChineseDictation ? "book.closed.fill" : (sample.isEnglishStudy ? "character.book.closed.fill" : "play.fill")))
                                            .font(.system(size: 13, weight: .bold))
                                        Text(sample.isChineseReading ? "去阅读" : (sample.isChineseDictation ? "去默写" : (sample.isEnglishStudy ? "去学英语" : "\(sample.estimatedMinutes)分")))
                                            .font(.system(size: 14.5, weight: .heavy, design: .rounded))
                                            .monospacedDigit()
                                    }
                                    .foregroundStyle(palette.titleInk)
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, canDefer ? 4 : 5.5)
                                    .background(
                                        Color.white.opacity(isHovered ? 0.84 : 0.58),
                                        in: Capsule()
                                    )
                                    .overlay(
                                        Capsule().stroke(
                                            palette.grainColor.opacity(isHovered ? 0.55 : 0.30),
                                            lineWidth: 1.1
                                        )
                                    )
                                    .shadow(color: palette.grainColor.opacity(0.18), radius: 2, y: 1)
                                    .scaleEffect(isHovered ? 1.04 : 1.0)
                                    .animation(.easeOut(duration: 0.16), value: isHovered)
                                    .fixedSize()
                                }
                                .buttonStyle(.plain)
                                .xiaoyaPointerHover()
                                .help(sample.isChineseReading ? "点击进入语文今日阅读（约 \(sample.estimatedMinutes) 分钟）" : (sample.isChineseDictation ? "点击进入语文今日默写（约 \(sample.estimatedMinutes) 分钟）" : (sample.isEnglishStudy ? "点击进入小芽英语今日学习（约 \(sample.estimatedMinutes) 分钟）" : "点击立即以「\(sample.focusGoalTitle)」开启 \(sample.estimatedMinutes) 分钟专注")))
                            }

                            if canDefer {
                                Button {
                                    onDefer()
                                } label: {
                                    HStack(spacing: 3) {
                                        Image(systemName: "arrow.uturn.right")
                                            .font(.system(size: 13, weight: .bold))
                                        Text("明天")
                                            .font(.system(size: 13, weight: .bold, design: .rounded))
                                    }
                                    .foregroundStyle(palette.titleInk.opacity(0.88))
                                    .padding(.horizontal, 7.5)
                                    .padding(.vertical, 2.5)
                                    .background(Color.white.opacity(0.76), in: Capsule())
                                    .overlay(
                                        Capsule().stroke(
                                            palette.grainColor.opacity(0.36),
                                            lineWidth: 1.0
                                        )
                                    )
                                    .fixedSize()
                                }
                                .buttonStyle(.plain)
                                .xiaoyaPointerHover()
                                .opacity(isHovered ? 1 : 0)
                                .allowsHitTesting(isHovered)
                                .animation(.easeOut(duration: 0.15), value: isHovered)
                                .help("推迟到明天完成")
                                .accessibilityLabel("推迟「\(sample.body)」到明天")
                            }
                        }
                        .fixedSize(horizontal: true, vertical: false)
                    }
                }
                .padding(.leading, 11)
                .padding(.trailing, 12)

                // Match-3 pre-pop white flash highlight
                if isPopping {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(Color.white.opacity(0.55))
                        .allowsHitTesting(false)
                }
            }
            .frame(height: faceHeight)
        }
        .frame(maxWidth: .infinity)
        .frame(height: height, alignment: .top)
        .offset(x: horizontalJitter, y: isHovered ? -1.5 : 0)
        .rotationEffect(.degrees(tiltAngle))
        .scaleEffect(
            x: isPopping ? 0.90 : (isSquashing ? 1.045 : (isHovered ? 1.014 : 1.0)),
            y: isPopping ? 0.88 : (isSquashing ? 0.90 : (isHovered ? 1.014 : 1.0)),
            anchor: .bottom
        )
        .animation(.spring(response: 0.22, dampingFraction: 0.56), value: isSquashing)
        .animation(.easeOut(duration: 0.10), value: isPopping)
        .animation(.spring(response: 0.26, dampingFraction: 0.72), value: isHovered)
        .contextMenu {
            if canStartFocus {
                Button {
                    onStartFocus()
                } label: {
                    Label(sample.isChineseReading ? "开始今日阅读" : (sample.isChineseDictation ? "开始今日默写" : (sample.isEnglishStudy ? "开始今日英语学习" : "开始 \(sample.estimatedMinutes) 分钟专注")), systemImage: sample.isChineseReading ? "book.fill" : (sample.isChineseDictation ? "book.closed.fill" : (sample.isEnglishStudy ? "character.book.closed.fill" : "play.fill")))
                }
            }
            if canEdit {
                Button {
                    onEdit()
                } label: {
                    Label("修改内容与时间", systemImage: "pencil")
                }
            }
            if canDefer {
                Button {
                    onDefer()
                } label: {
                    Label("推迟到明天", systemImage: "arrow.uturn.right")
                }
            }
            if sample.requiresPractice {
                Label("线下完成请家长确认", systemImage: "person.crop.circle")
            } else {
                Button {
                    onComplete()
                } label: {
                    Label("标记已完成", systemImage: "checkmark.circle")
                }
            }
        }
    }

    private func blockMetaBadge(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 13, weight: .bold, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(palette.titleInk.opacity(0.84))
            .lineLimit(1)
            .padding(.horizontal, 6.5)
            .padding(.vertical, 1)
            .background(Color.white.opacity(0.46), in: Capsule())
    }
}

// MARK: - Match-3 Multi-Particle Pop Burst & Shockwave Ring

private struct HomeworkBlockPopBurst: View {
    let palette: HomeworkSubjectStyle.WoodPalette
    let isGrandFinale: Bool

    @State private var phase: CGFloat = 0

    var body: some View {
        HomeworkBlockPopBurstContent(
            palette: palette,
            isGrandFinale: isGrandFinale,
            phase: phase
        )
        .onAppear {
            withAnimation(.easeOut(duration: isGrandFinale ? 0.95 : 0.68)) {
                phase = 1.0
            }
        }
    }
}

private struct HomeworkBlockPopBurstContent: View, @preconcurrency Animatable {
    private struct ParticleSpec: Identifiable {
        let id: Int
        let dx: CGFloat
        let peakUpY: CGFloat
        let dropY: CGFloat
        let size: CGFloat
        let rotation: Double
        let isWoodChip: Bool
        let tintIndex: Int
    }

    let palette: HomeworkSubjectStyle.WoodPalette
    let isGrandFinale: Bool
    var phase: CGFloat

    var animatableData: CGFloat {
        get { phase }
        set { phase = newValue }
    }

    private var particles: [ParticleSpec] {
        let count = isGrandFinale ? 26 : 18
        return (0..<count).map { i in
            let frac = Double(i) / Double(count)
            let angle = frac * 2.0 * .pi + (i.isMultiple(of: 2) ? 0.18 : -0.14)
            let spreadX: CGFloat = isGrandFinale ? 155 : 138
            let spreadY: CGFloat = isGrandFinale ? 96 : 62
            let radial = CGFloat(0.55 + Double((i * 37) % 10) * 0.06)
            return ParticleSpec(
                id: i,
                dx: CGFloat(cos(angle)) * spreadX * radial,
                peakUpY: CGFloat(sin(angle)) * spreadY * radial - (isGrandFinale ? 46 : 24),
                dropY: CGFloat(28 + (i % 5) * 11),
                size: CGFloat(i % 3 == 0 ? 11 : (i % 3 == 1 ? 8 : 14)),
                rotation: Double((i * 53) % 240 - 120),
                isWoodChip: i % 2 == 0,
                tintIndex: i % 4
            )
        }
    }

    private func particleColor(_ tintIndex: Int) -> Color {
        if isGrandFinale {
            let finaleColors: [Color] = [
                Color(red: 0.95, green: 0.66, blue: 0.16),
                Color(red: 0.88, green: 0.45, blue: 0.24),
                Color(red: 0.18, green: 0.62, blue: 0.48),
                Color(red: 0.26, green: 0.56, blue: 0.86),
            ]
            return finaleColors[tintIndex % finaleColors.count]
        }
        switch tintIndex {
        case 0: return palette.sideEdge
        case 1: return palette.accentInk
        case 2: return Color(red: 0.96, green: 0.72, blue: 0.18)
        default: return palette.topDark
        }
    }

    var body: some View {
        ZStack {
            // Expanding luminous pop ring
            Capsule()
                .stroke(
                    (isGrandFinale ? Color(red: 0.96, green: 0.70, blue: 0.18) : palette.accentInk)
                        .opacity(Double(max(0, 0.78 * (1 - phase)))),
                    lineWidth: max(1, 3.5 * (1 - phase))
                )
                .frame(width: 240 * (0.45 + 0.85 * phase), height: 54 * (0.55 + 0.85 * phase))

            // Parabolic flying wooden chips & sparkle stars
            ForEach(particles) { p in
                let x = p.dx * phase
                let gravityDrop = p.dropY * phase * phase
                let y = p.peakUpY * phase + gravityDrop
                let alpha = Double(max(0, 1.0 - pow(phase, 1.55)))
                let scale = max(0.25, 1.12 - 0.68 * phase)

                Group {
                    if p.isWoodChip {
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .fill(particleColor(p.tintIndex))
                            .frame(width: p.size * 1.25, height: p.size * 0.72)
                    } else {
                        Image(systemName: p.id.isMultiple(of: 3) ? "sparkle" : "star.fill")
                            .font(.system(size: p.size + 3, weight: .bold))
                            .foregroundStyle(particleColor(p.tintIndex))
                    }
                }
                .opacity(alpha)
                .scaleEffect(scale)
                .rotationEffect(.degrees(p.rotation * Double(phase)))
                .offset(x: x, y: y)
            }
        }
    }
}

// MARK: - Golden Stardust Orb Flying Leftward Toward Dabing & Growth Space

private struct FlyingStardustOrb: View {
    let color: Color
    @State private var progress: CGFloat = 0

    var body: some View {
        FlyingStardustOrbContent(color: color, progress: progress)
            .onAppear {
                withAnimation(.easeInOut(duration: 0.68)) {
                    progress = 1.0
                }
            }
    }
}

private struct FlyingStardustOrbContent: View, @preconcurrency Animatable {
    let color: Color
    var progress: CGFloat

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        let x: CGFloat = -230 * progress
        let arcY: CGFloat = -92 * sin(progress * .pi) - 24 * progress
        let alpha = Double(progress < 0.75 ? 1.0 : max(0, (1.0 - progress) / 0.25))

        ZStack {
            Circle()
                .fill(color.opacity(0.32))
                .frame(width: 26, height: 26)
                .blur(radius: 4)
            Image(systemName: "star.fill")
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(color)
        }
        .scaleEffect(0.75 + 0.45 * sin(progress * .pi))
        .opacity(alpha)
        .offset(x: x, y: arcY)
    }
}

// MARK: - Homework >3-Day Rollover Confirmation Preview Sheet

private struct HomeworkRolloverPreviewSheet: View {
    let prompt: PlatformHomeworkRolloverPrompt
    let isApplying: Bool
    let onConfirm: () -> Void
    let onCancel: () -> Void

    private func shortDay(_ iso: String?) -> String {
        guard let iso, iso.count >= 10 else { return iso ?? "" }
        return String(iso.dropFirst(5)).replacingOccurrences(of: "-", with: "/")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Image(systemName: "calendar.badge.clock")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(Color(red: 0.72, green: 0.36, blue: 0.08))
                VStack(alignment: .leading, spacing: 2) {
                    Text("自动顺延后续作业计划")
                        .font(.system(size: 17, weight: .bold, design: .rounded))
                    Text("已叠加 \(prompt.backlogDays) 天 · 今天只保留第 1 天（\(shortDay(prompt.firstPendingDay))）未完成任务，其余整体顺延 \(prompt.shiftDeltaDays) 天")
                        .font(.system(size: 13.5, weight: .medium, design: .rounded))
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("今天保留完成（\(prompt.keepTodayCount) 项 · 原 \(shortDay(prompt.firstPendingDay))）")
                            .font(.system(size: 14, weight: .bold, design: .rounded))
                            .foregroundStyle(Color(red: 0.14, green: 0.46, blue: 0.30))

                        ForEach(prompt.keepTodayItems) { item in
                            HStack(spacing: 8) {
                                Text(item.subject)
                                    .font(.system(size: 13, weight: .bold, design: .rounded))
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background(HomeworkSubjectStyle.color(for: item.subject).opacity(0.14), in: Capsule())
                                    .foregroundStyle(HomeworkSubjectStyle.color(for: item.subject))
                                Text(item.title)
                                    .font(.system(size: 13.5, weight: .medium, design: .rounded))
                                    .lineLimit(1)
                                Spacer()
                                Text("留在今天")
                                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                                    .foregroundStyle(Color(red: 0.14, green: 0.46, blue: 0.30))
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Color(red: 0.93, green: 0.98, blue: 0.95), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                        }
                    }

                    if !prompt.previewItems.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("自动顺延到后续日期（\(prompt.shiftForwardCount) 项 · 含每日习惯补做与学科排期）")
                                .font(.system(size: 14, weight: .bold, design: .rounded))
                                .foregroundStyle(Color(red: 0.64, green: 0.32, blue: 0.06))

                            ForEach(prompt.previewItems) { item in
                                HStack(spacing: 8) {
                                    Text(item.subject)
                                        .font(.system(size: 13, weight: .bold, design: .rounded))
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 2)
                                        .background(HomeworkSubjectStyle.color(for: item.subject).opacity(0.14), in: Capsule())
                                        .foregroundStyle(HomeworkSubjectStyle.color(for: item.subject))
                                    Text(item.title)
                                        .font(.system(size: 13.5, weight: .medium, design: .rounded))
                                        .lineLimit(1)
                                    Spacer()
                                    Text("\(shortDay(item.fromDate)) → \(shortDay(item.toDate))")
                                        .font(.system(size: 13, weight: .semibold, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                            }
                        }
                    }
                }
                .padding(.vertical, 2)
            }
            .frame(maxHeight: 320)

            HStack(spacing: 10) {
                Text("确认后当天随时支持「一键撤销」")
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
                Spacer()
                Button("取消") {
                    onCancel()
                }
                .keyboardShortcut(.cancelAction)
                Button(isApplying ? "正在顺延…" : "确认自动顺延") {
                    onConfirm()
                }
                .buttonStyle(.borderedProminent)
                .disabled(isApplying)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 500)
    }
}
