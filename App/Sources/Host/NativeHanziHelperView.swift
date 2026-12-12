import AppKit
import SwiftUI
import XiaoyaCore

// MARK: - Bounded @MainActor Render & Structure Cache

@MainActor
final class HanziGlyphRenderCache {
    static let shared = HanziGlyphRenderCache()

    private let maxEntries = 128
    private var glyphByChar: [String: HanziRenderedGlyph] = [:]
    private var glyphOrder: [String] = []
    private var missingChars: Set<String> = []
    private var analysisByChar: [String: HanziStructureAnalysis] = [:]
    private var analysisOrder: [String] = []

    private init() {}

    func glyph(for data: HanziCharData) -> HanziRenderedGlyph {
        let key = data.char
        if let cached = glyphByChar[key],
           cached.data.strokes == data.strokes,
           cached.data.medians.count == data.medians.count {
            return cached
        }
        let rendered = HanziRenderedGlyph(data)
        storeGlyph(rendered, forKey: key)
        return rendered
    }

    func glyph(forChar char: String) -> HanziRenderedGlyph? {
        guard !char.isEmpty else { return nil }
        if let cached = glyphByChar[char] {
            return cached
        }
        if missingChars.contains(char) {
            return nil
        }
        guard let data = HanziStrokeDatabase.shared.getCharData(char) else {
            if missingChars.count >= maxEntries {
                missingChars.removeAll(keepingCapacity: true)
            }
            missingChars.insert(char)
            return nil
        }
        let rendered = HanziRenderedGlyph(data)
        storeGlyph(rendered, forKey: char)
        return rendered
    }

    func structureAnalysis(for glyph: HanziRenderedGlyph) -> HanziStructureAnalysis {
        let key = glyph.data.char
        if let cached = analysisByChar[key] {
            return cached
        }
        let analysis = HanziVisualEngine.analyze(glyph)
        storeAnalysis(analysis, forKey: key)
        return analysis
    }

    private func storeGlyph(_ glyph: HanziRenderedGlyph, forKey key: String) {
        missingChars.remove(key)
        if glyphByChar[key] != nil {
            analysisByChar.removeValue(forKey: key)
            analysisOrder.removeAll { $0 == key }
        } else {
            if glyphOrder.count >= maxEntries {
                let evicted = glyphOrder.removeFirst()
                glyphByChar.removeValue(forKey: evicted)
            }
            glyphOrder.append(key)
        }
        glyphByChar[key] = glyph
    }

    private func storeAnalysis(_ analysis: HanziStructureAnalysis, forKey key: String) {
        if analysisByChar[key] == nil {
            if analysisOrder.count >= maxEntries {
                let evicted = analysisOrder.removeFirst()
                analysisByChar.removeValue(forKey: evicted)
            }
            analysisOrder.append(key)
        }
        analysisByChar[key] = analysis
    }
}

// MARK: - Vector 米字格 & Textbook Step-by-Step Grid Views

struct HanziWritingMatView: View {
    var glyph: HanziRenderedGlyph?
    var step: Int = 0
    var progress: CGFloat = 1

    var body: some View {
        HanziVisualDiagramView(
            glyph: glyph,
            gridKind: .mi,
            mode: .strokeOrder(step: step, progress: progress)
        )
    }
}

struct HanziStepGridView: View {
    let glyph: HanziRenderedGlyph
    let active: Int
    let onSelect: (Int) -> Void

    private let greenDeep = Color(red: 0.043, green: 0.431, blue: 0.310)

    var body: some View {
        GeometryReader { area in
            let count = glyph.outlines.count
            let gap = min(8.0, max(5.0, area.size.width * 0.015))
            let layout = optimalGrid(count: count, size: area.size, gap: gap)
            let rows = max(1, (count + layout.columns - 1) / max(1, layout.columns))
            let totalW = layout.side * CGFloat(layout.columns) + gap * CGFloat(max(0, layout.columns - 1))
            let totalH = layout.side * CGFloat(rows) + gap * CGFloat(max(0, rows - 1))

            ZStack(alignment: .topLeading) {
                ForEach(0..<count, id: \.self) { index in
                    cell(index, side: layout.side)
                        .position(
                            x: CGFloat(index % layout.columns) * (layout.side + gap) + layout.side * 0.5,
                            y: CGFloat(index / layout.columns) * (layout.side + gap) + layout.side * 0.5
                        )
                }
            }
            .frame(width: max(0, totalW), height: max(0, totalH))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func optimalGrid(count: Int, size: CGSize, gap: CGFloat) -> (columns: Int, side: CGFloat) {
        guard count > 0 else { return (1, 0) }
        let first = min(count, 4)
        let last = min(max(count, 4), 9)
        var best = (columns: first, side: CGFloat(0))
        for cols in first...last {
            let rows = (count + cols - 1) / cols
            let side = min(
                (size.width - gap * CGFloat(cols - 1)) / CGFloat(cols),
                (size.height - gap * CGFloat(rows - 1)) / CGFloat(rows)
            )
            if side > best.side { best = (cols, side) }
        }
        return (best.columns, min(92, max(24, best.side)))
    }

    private func cell(_ index: Int, side: CGFloat) -> some View {
        let isActive = index == active
        let shape = RoundedRectangle(cornerRadius: max(6, side * 0.14), style: .continuous)
        return Button { onSelect(index) } label: {
            Canvas { ctx, _ in
                glyph.paint(
                    ctx,
                    transform: HanziRenderedGlyph.transform(side: side, inset: side * 0.14),
                    active: index,
                    progress: 1
                )
            }
            .overlay(alignment: .topLeading) {
                Text("\(index + 1)")
                    .font(.system(size: max(8, min(13, side * 0.18)), weight: .bold, design: .rounded))
                    .foregroundStyle(isActive ? greenDeep : Color(red: 0.48, green: 0.59, blue: 0.53))
                    .padding([.top, .leading], side * 0.08)
            }
            .frame(width: side, height: side)
            .background(
                isActive ? Color(red: 0.902, green: 0.965, blue: 0.925) : Color(red: 0.973, green: 0.984, blue: 0.973),
                in: shape
            )
            .overlay(shape.strokeBorder(isActive ? greenDeep : Color(red: 0.812, green: 0.878, blue: 0.831), lineWidth: isActive ? 1.8 : 1))
            .contentShape(shape)
        }
        .buttonStyle(.plain)
    }
}

/// Shared OS-level textbook Hanzi Detail Card (Pinyin + Radical/Strokes/Structure + Step Grid + Common Words + Tip).
/// Reused by both 「问生字 · 学笔顺」 (`NativeHanziOverlay`) and 「小芽语文」 (`ChineseStudyStrokeOverlay`).
struct HanziDetailCardView: View {
    let charData: HanziCharData?
    let glyph: HanziRenderedGlyph?
    let step: Int
    let fallbackStatusText: String
    let isStatusError: Bool
    let onSelectStep: (Int) -> Void
    var onSpeakWord: ((String) -> Void)? = nil
    var accent: Color = Color(red: 0.14, green: 0.48, blue: 0.35)

    private var ink: Color { XiaoyaPalette.ink }
    private var muted: Color { XiaoyaPalette.secondaryInk }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(charData.map { $0.pinyin.isEmpty ? $0.char : $0.pinyin } ?? "—")
                    .font(.system(size: 30, weight: .semibold, design: .rounded))
                    .foregroundStyle(accent)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text(charData?.metadataSummary ?? "部首 · 笔画 · 结构")
                    .font(.system(size: 15, weight: .medium, design: .rounded))
                    .foregroundStyle(muted)
                    .lineLimit(1)
            }

            XiaoyaHairlineDivider()

            if let glyph, !glyph.outlines.isEmpty {
                HanziStepGridView(glyph: glyph, active: step) { idx in
                    onSelectStep(idx)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Text("这里会展示语文课本同款「分步笔顺图解」")
                    .font(.system(size: 13.5, weight: .regular))
                    .foregroundStyle(XiaoyaPalette.tertiaryInk)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            XiaoyaHairlineDivider()

            if let item = charData {
                VStack(alignment: .leading, spacing: 8) {
                    Text("小学常用组词")
                        .font(.system(size: 14, weight: .medium, design: .rounded))
                        .foregroundStyle(muted)
                    if item.words.isEmpty {
                        Text("暂未收录小学常用组词")
                            .font(.system(size: 15))
                            .foregroundStyle(XiaoyaPalette.tertiaryInk)
                    } else {
                        HStack(spacing: 8) {
                            ForEach(item.words.prefix(4), id: \.self) { word in
                                if let onSpeakWord {
                                    Button {
                                        onSpeakWord(word)
                                    } label: {
                                        Text(word)
                                            .font(.custom("STKaiti", size: 16).weight(.bold))
                                            .foregroundStyle(ink)
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 6)
                                            .frame(maxWidth: .infinity)
                                            .background(XiaoyaPalette.subtleSurface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                                    .strokeBorder(XiaoyaPalette.hairline, lineWidth: 0.8)
                                            )
                                    }
                                    .buttonStyle(.plain)
                                    .xiaoyaPointerHover()
                                    .help("点一下听「\(word)」读音")
                                } else {
                                    Text(word)
                                        .font(.custom("STKaiti", size: 16).weight(.bold))
                                        .foregroundStyle(ink)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 6)
                                        .frame(maxWidth: .infinity)
                                        .background(XiaoyaPalette.subtleSurface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                                .strokeBorder(XiaoyaPalette.hairline, lineWidth: 0.8)
                                        )
                                }
                            }
                        }
                    }
                }
            }

            Text(
                (charData?.tip.isEmpty == false)
                    ? charData!.tip
                    : (isStatusError ? fallbackStatusText : "轻点左侧米字格或右侧任意一步笔顺图，可反复观看写法")
            )
            .font(.system(size: 14, weight: .regular))
            .foregroundStyle(isStatusError ? XiaoyaPalette.statusAmber : muted)
            .lineLimit(2)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .xiaoyaPaperCard(cornerRadius: 20, padding: 18)
    }
}

// MARK: - Full Floating Liquid Glass Overlay: 「问生字 · 学笔顺」

@MainActor
struct NativeHanziOverlay: View {
    private enum MatDisplayMode: String, CaseIterable { case strokeOrder = "笔顺"; case structure = "结构" }

    @ObservedObject var controller: HanziController
    let accent: Color
    let onClose: () -> Void

    @State private var step: Int = 0
    @State private var strokeStart: Date? = nil
    @State private var playbackNonce: Int = 0
    @State private var jumpStep: Int? = nil
    @State private var matMode: MatDisplayMode = .strokeOrder
    @State private var showStructureRegions: Bool = true
    @State private var showStructureGuides: Bool = true
    @State private var highlightMainStroke: Bool = false
    @FocusState private var searchFocused: Bool

    private var ink: Color { XiaoyaPalette.ink }
    private var muted: Color { XiaoyaPalette.secondaryInk }
    private var brandAccent: Color { accent }

    private var activeGlyph: HanziRenderedGlyph? {
        controller.currentChar.map { HanziGlyphRenderCache.shared.glyph(for: $0) }
    }

    private var activeStructure: HanziStructureAnalysis? {
        activeGlyph.map { HanziGlyphRenderCache.shared.structureAnalysis(for: $0) }
    }

    var body: some View {
        XiaoyaOverlayShell(
            title: "问生字",
            subtitle: "动态笔顺 · 结构拆解 · 常用组词",
            symbol: "character.book.closed",
            accent: brandAccent,
            maxWidth: 1020,
            maxHeight: 680,
            usePaperStage: true,
            stagePadding: 20,
            closeHelp: "关闭问生字",
            onClose: onClose,
            center: {
                headerSearchField
            },
            trailing: {
                EmptyView()
            },
            content: {
                HStack(alignment: .top, spacing: 16) {
                    leftMatColumn
                        .frame(maxWidth: .infinity)
                    rightInfoColumn
                        .frame(maxWidth: .infinity)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            },
            overlayLayer: {
                if controller.isRecording {
                    listeningOverlay
                        .allowsHitTesting(false)
                        .transition(.opacity)
                }
            }
        )
        .task(id: playbackNonce) {
            await runStrokeAnimation()
        }
        .task(id: controller.currentChar.map { $0.char + ":" + $0.pinyin }) {
            await controller.improveCurrentWords()
        }
        .onChange(of: controller.currentChar?.char) { _, _ in
            replay(from: nil)
        }
        .onChange(of: matMode) { _, newMode in
            if newMode == .strokeOrder {
                replay(from: nil)
            } else {
                strokeStart = nil
                playbackNonce &+= 1
            }
        }
        .onDisappear {
            controller.endHoldToTalk(forceCancel: true)
        }
    }

    private var headerSearchField: some View {
        let canLookup = !controller.isBusy && !controller.queryInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(muted)
            TextField("输入汉字、词语或拼音（如 蝴蝶的蝶 / die）回车查笔顺", text: $controller.queryInput)
                .textFieldStyle(.plain)
                .font(.system(size: 15, weight: .regular))
                .foregroundStyle(ink)
                .focused($searchFocused)
                .onSubmit {
                    controller.lookupText(controller.queryInput)
                }
            if !controller.queryInput.isEmpty {
                Button {
                    controller.queryInput = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 15))
                        .foregroundStyle(XiaoyaPalette.tertiaryInk)
                }
                .buttonStyle(.plain)
                .xiaoyaPointerHover()
            }
            Button("查字") {
                controller.lookupText(controller.queryInput)
            }
            .buttonStyle(XiaoyaSecondaryButtonStyle(accent: brandAccent, emphasized: canLookup, compact: true))
            .disabled(!canLookup)
        }
        .padding(.leading, 13)
        .padding(.trailing, 4)
        .padding(.vertical, 4)
        .frame(maxWidth: 460)
        .xiaoyaFrostedHUD(in: Capsule())
    }

    private var leftMatColumn: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 8) {
                if let glyph = activeGlyph, !glyph.outlines.isEmpty {
                    Text("「\(glyph.data.char)」")
                        .font(.custom("STKaiti", size: 20).weight(.bold))
                        .foregroundStyle(ink)

                    matModePicker

                    Spacer(minLength: 4)

                    if matMode == .strokeOrder {
                        Text("第 \(min(step + 1, glyph.outlines.count)) / \(glyph.outlines.count) 笔")
                            .font(.system(size: 15, weight: .medium, design: .monospaced))
                            .foregroundStyle(brandAccent)
                    } else {
                        Text(activeStructure?.structureLabel ?? glyph.data.structure)
                            .font(.system(size: 15, weight: .semibold, design: .rounded))
                            .foregroundStyle(brandAccent)
                    }
                } else {
                    Text("标准米字格")
                        .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(ink)
                    Spacer()
                    Text("输入或按住右下角说话")
                        .font(.system(size: 14))
                        .foregroundStyle(muted)
                }
            }

            XiaoyaHairlineDivider()

            GeometryReader { area in
                let side = min(area.size.width, area.size.height)
                ZStack {
                    if let glyph = activeGlyph {
                        if matMode == .structure, let analysis = activeStructure {
                            HanziVisualDiagramView(
                                glyph: glyph,
                                gridKind: .mi,
                                mode: .structure(
                                    analysis: analysis,
                                    showRegions: showStructureRegions,
                                    showGuides: showStructureGuides,
                                    highlightMainStroke: highlightMainStroke
                                )
                            )
                        } else {
                            Button { replay(from: nil) } label: {
                                TimelineView(.animation(paused: strokeStart == nil)) { tick in
                                    HanziWritingMatView(glyph: glyph, step: step, progress: strokeProgress(at: tick.date))
                                }
                            }
                            .buttonStyle(.plain)
                            .xiaoyaPointerHover()
                            .help("轻点米字格重新播放笔顺")
                        }
                    } else {
                        HanziWritingMatView()
                        VStack(spacing: 12) {
                            Text("有字不会写？")
                                .font(.system(size: 24, weight: .semibold, design: .rounded))
                                .foregroundStyle(ink)
                            Text("在顶部输入汉字或拼音，或按住右下角按钮问我")
                                .font(.system(size: 13))
                                .foregroundStyle(muted)
                                .padding(.bottom, 6)
                            examplePill("蝴蝶的蝶怎么写")
                            examplePill("温暖两个字怎么写")
                        }
                        .padding(18)
                    }
                }
                .frame(width: side, height: side)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            if matMode == .structure, let analysis = activeStructure {
                structureLegendStrip(analysis)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .xiaoyaPaperCard(cornerRadius: 20, padding: 18)
    }

    private var matModePicker: some View {
        HStack(spacing: 2) {
            ForEach(MatDisplayMode.allCases, id: \.self) { mode in
                let selected = matMode == mode
                Button {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        matMode = mode
                    }
                } label: {
                    Text(mode.rawValue)
                        .font(.system(size: 14, weight: selected ? .semibold : .medium, design: .rounded))
                        .foregroundStyle(selected ? .white : muted)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(
                            selected ? brandAccent : Color.clear,
                            in: Capsule()
                        )
                }
                .buttonStyle(.plain)
                .xiaoyaPointerHover()
            }
        }
        .padding(2)
        .background(XiaoyaPalette.subtleSurface, in: Capsule())
        .overlay(Capsule().strokeBorder(XiaoyaPalette.hairline, lineWidth: 0.8))
    }

    private func structureLegendStrip(_ analysis: HanziStructureAnalysis) -> some View {
        let radicalDot = Color(red: 0.184, green: 0.569, blue: 0.424)
        let secondaryDot = Color(red: 0.090, green: 0.231, blue: 0.196)
        return VStack(alignment: .leading, spacing: 7) {
            XiaoyaHairlineDivider()

            HStack(spacing: 10) {
                ForEach(analysis.components) { comp in
                    HStack(spacing: 4) {
                        Circle()
                            .fill(comp.role == .radical ? radicalDot : secondaryDot)
                            .frame(width: 7, height: 7)
                        Text(comp.label)
                            .font(.system(size: 14, weight: .semibold, design: .rounded))
                            .foregroundStyle(ink)
                    }
                }
                Spacer(minLength: 4)
                ForEach(analysis.ratioBadges.prefix(2), id: \.self) { badge in
                    Text(badge)
                        .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(brandAccent)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2.5)
                        .background(brandAccent.opacity(0.10), in: Capsule())
                }
            }

            HStack(spacing: 6) {
                structureToggleChip("分区色块", isOn: $showStructureRegions)
                structureToggleChip("比例线", isOn: $showStructureGuides)
                structureToggleChip("高亮主笔", isOn: $highlightMainStroke)
                Spacer(minLength: 0)
            }

            Text(analysis.teachingTip)
                .font(.system(size: 14, weight: .regular))
                .foregroundStyle(muted)
                .lineLimit(2)
        }
    }

    private func structureToggleChip(_ title: String, isOn: Binding<Bool>) -> some View {
        Button {
            withAnimation(.easeInOut(duration: 0.14)) {
                isOn.wrappedValue.toggle()
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: isOn.wrappedValue ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 13.5, weight: .semibold))
                Text(title)
                    .font(.system(size: 14, weight: .medium, design: .rounded))
            }
            .foregroundStyle(isOn.wrappedValue ? brandAccent : muted)
            .padding(.horizontal, 8)
            .padding(.vertical, 3.5)
            .background(
                isOn.wrappedValue ? brandAccent.opacity(0.10) : XiaoyaPalette.subtleSurface,
                in: Capsule()
            )
            .overlay(
                Capsule().strokeBorder(
                    isOn.wrappedValue ? brandAccent.opacity(0.35) : XiaoyaPalette.hairline,
                    lineWidth: 0.8
                )
            )
        }
        .buttonStyle(.plain)
        .xiaoyaPointerHover()
    }

    private func examplePill(_ text: String) -> some View {
        Button {
            controller.queryInput = text
            controller.lookupText(text)
        } label: {
            Text("「\(text)？」")
        }
        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: brandAccent, emphasized: true))
    }

    private var rightInfoColumn: some View {
        VStack(spacing: 12) {
            if let chars = controller.lastResult?.chars, !chars.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 7) {
                        ForEach(Array(chars.enumerated()), id: \.offset) { idx, item in
                            let active = idx == controller.selectedIndex
                            Button {
                                controller.selectedIndex = idx
                                replay(from: nil)
                            } label: {
                                Text(item.pinyin.isEmpty ? item.char : "\(item.char) · \(item.pinyin)")
                            }
                            .buttonStyle(XiaoyaGlassPillButtonStyle(accent: brandAccent, isActive: active, compact: true))
                        }
                    }
                    .padding(.vertical, 2)
                }
                .frame(height: 32)
            } else if !controller.statusText.isEmpty {
                HStack {
                    Text(controller.statusText)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(controller.isStatusError ? XiaoyaPalette.statusAmber : muted)
                        .lineLimit(1)
                    Spacer()
                }
                .padding(.horizontal, 4)
            }

            HanziDetailCardView(
                charData: controller.currentChar,
                glyph: activeGlyph,
                step: step,
                fallbackStatusText: controller.statusText,
                isStatusError: controller.isStatusError,
                onSelectStep: { idx in
                    if matMode != .strokeOrder { matMode = .strokeOrder }
                    replay(from: idx)
                },
                accent: brandAccent
            )

            holdToTalkButton
        }
    }

    private var holdToTalkButton: some View {
        let title: String = {
            if controller.isBusy { return "正在识别并查找标准笔顺…" }
            if !controller.isRecording { return "按住说话，问不会写的字" }
            return controller.isCancelZone ? "松开取消提问" : "松开立即查笔顺"
        }()
        let tint: Color = {
            if controller.isCancelZone { return XiaoyaPalette.statusCoral }
            return brandAccent
        }()

        return HStack(spacing: 8) {
            Image(systemName: "mic.fill")
                .font(.system(size: 14, weight: .semibold))
            Text(title)
                .font(.system(size: 14, weight: .semibold, design: .rounded))
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity)
        .frame(height: 46)
        .background(
            LinearGradient(
                colors: [tint.opacity(0.98), tint.opacity(0.90)],
                startPoint: .top,
                endPoint: .bottom
            ),
            in: Capsule()
        )
        .overlay(
            Capsule()
                .strokeBorder(
                    LinearGradient(
                        colors: [Color.white.opacity(0.32), Color.white.opacity(0.05)],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 0.85
                )
        )
        .shadow(color: tint.opacity(0.22), radius: 8, y: 3)
        .contentShape(Capsule())
        .xiaoyaPointerHover(enabled: !controller.isBusy)
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    guard !controller.isBusy else { return }
                    if !controller.isRecording {
                        controller.beginHoldToTalk()
                    }
                    controller.updateHoldCancelZone(value.translation.height < -80)
                }
                .onEnded { _ in
                    controller.endHoldToTalk()
                }
        )
    }

    private var listeningOverlay: some View {
        let tint = controller.isCancelZone ? Color(red: 0.878, green: 0.329, blue: 0.173) : Color(red: 0.063, green: 0.725, blue: 0.506)
        return ZStack {
            Color(red: 0.063, green: 0.149, blue: 0.118).opacity(0.32)
                .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))

            VStack(spacing: 14) {
                ZStack {
                    Circle().fill(tint.opacity(0.16)).frame(width: 96 + 48 * controller.micLevel)
                    Circle().fill(tint.opacity(0.30)).frame(width: 84 + 24 * controller.micLevel)
                    Circle().fill(tint).frame(width: 74, height: 74)
                    Image(systemName: "mic.fill")
                        .font(.system(size: 30, weight: .semibold))
                        .foregroundStyle(.white)
                }
                .frame(height: 112)

                Text(controller.isCancelZone ? "松开取消" : "正在听你说…")
                    .font(.system(size: 21, weight: .bold))
                    .foregroundStyle(.white)
                Text(controller.isCancelZone ? "向下移回继续说话" : "松手立即查笔顺 · 上滑取消")
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.82))
            }
            .frame(width: 300, height: 240)
            .background(
                (controller.isCancelZone ? Color(red: 0.298, green: 0.114, blue: 0.082) : Color(red: 0.082, green: 0.220, blue: 0.180)).opacity(0.95),
                in: RoundedRectangle(cornerRadius: 26, style: .continuous)
            )
            .shadow(color: .black.opacity(0.28), radius: 18, y: 8)
        }
    }

    private func replay(from index: Int?) {
        jumpStep = index
        step = index ?? 0
        strokeStart = nil
        playbackNonce &+= 1
    }

    private func strokeProgress(at date: Date) -> CGFloat {
        guard let strokeStart else { return 1 }
        let t = min(1, max(0, date.timeIntervalSince(strokeStart) / 0.74))
        return 0.5 - 0.5 * cos(.pi * t)
    }

    private func runStrokeAnimation() async {
        guard matMode == .strokeOrder, let glyph = activeGlyph, !glyph.outlines.isEmpty else { return }
        let steps = jumpStep.map { [$0] } ?? Array(glyph.outlines.indices)
        do {
            repeat {
                for idx in steps {
                    try Task.checkCancellation()
                    step = idx
                    strokeStart = .now
                    try await Task.sleep(for: .milliseconds(740))
                    strokeStart = nil
                    if jumpStep == nil {
                        try await Task.sleep(for: .milliseconds(220))
                    }
                }
                if jumpStep == nil {
                    try await Task.sleep(for: .milliseconds(1500))
                }
            } while jumpStep == nil && !Task.isCancelled
        } catch {}
    }
}

// MARK: - Permanent Desktop Widget: 「问生字」 (Direct Quick Lookup + Mini 米字格 + Hold-to-Talk)

@MainActor
struct NativeGlassHanziWidget: View {
    @ObservedObject var controller: HanziController
    let accent: Color
    let onExpandFullOverlay: () -> Void

    @State private var quickText: String = ""
    @State private var step: Int = 0
    @State private var strokeStart: Date? = nil
    @State private var playbackNonce: Int = 0

    private var ink: Color { XiaoyaPalette.ink }
    private var muted: Color { XiaoyaPalette.secondaryInk }
    private var greenDeep: Color { accent }

    private var activeGlyph: HanziRenderedGlyph? {
        controller.currentChar.map { HanziGlyphRenderCache.shared.glyph(for: $0) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "character.book.closed.fill")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(greenDeep)
                Text("问生字")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(ink)
                if let ch = controller.currentChar {
                    Text("\(ch.pinyin) · \(ch.strokeCount)画")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(greenDeep)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                Button(action: onExpandFullOverlay) {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 13.5, weight: .bold))
                        .foregroundStyle(muted)
                        .frame(width: 24, height: 24)
                        .background(Color.white.opacity(0.55), in: Circle())
                }
                .buttonStyle(.plain)
                .help("展开完整分步笔顺浮层")
            }

            HStack(spacing: 10) {
                ZStack {
                    if let glyph = activeGlyph {
                        Button {
                            playbackNonce &+= 1
                        } label: {
                            TimelineView(.animation(paused: strokeStart == nil)) { tick in
                                let prog: CGFloat = strokeStart.map {
                                    let t = min(1, max(0, tick.date.timeIntervalSince($0) / 0.68))
                                    return 0.5 - 0.5 * cos(.pi * t)
                                } ?? 1
                                HanziWritingMatView(glyph: glyph, step: step, progress: prog)
                            }
                        }
                        .buttonStyle(.plain)
                        .help("点一下重播笔顺")
                    } else {
                        Button(action: onExpandFullOverlay) {
                            ZStack {
                                HanziWritingMatView()
                                Text("字")
                                    .font(.system(size: 32, weight: .bold))
                                    .foregroundStyle(greenDeep.opacity(0.28))
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .aspectRatio(1, contentMode: .fit)
                .frame(maxHeight: .infinity)

                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 4) {
                        TextField("输字/拼音", text: $quickText)
                            .textFieldStyle(.plain)
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(ink)
                            .onSubmit {
                                let q = quickText.trimmingCharacters(in: .whitespacesAndNewlines)
                                guard !q.isEmpty else { return }
                                controller.queryInput = q
                                controller.lookupText(q)
                            }
                        Button {
                            let q = quickText.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !q.isEmpty else { return }
                            controller.queryInput = q
                            controller.lookupText(q)
                        } label: {
                            Image(systemName: "arrow.right.circle.fill")
                                .font(.system(size: 14))
                                .foregroundStyle(greenDeep)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(Color.white.opacity(0.68), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                    HStack(spacing: 4) {
                        ForEach(controller.recentChars.prefix(4), id: \.self) { ch in
                            let isCur = controller.currentChar?.char == ch
                            Button(ch) {
                                controller.queryInput = ch
                                controller.lookupText(ch)
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(isCur ? .white : ink)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 4)
                            .background(isCur ? greenDeep : Color.white.opacity(0.60), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                    }

                    if controller.isStatusError {
                        Text(controller.statusText)
                            .font(.system(size: 13.5))
                            .foregroundStyle(Color(red: 0.78, green: 0.35, blue: 0.12))
                            .lineLimit(3)
                            .help(controller.statusText)
                    }

                    Spacer(minLength: 0)

                    HStack(spacing: 5) {
                        Image(systemName: "mic.fill")
                            .font(.system(size: 14, weight: .bold))
                        Text(controller.isBusy ? "识别中…" : (controller.isRecording ? "松手查笔顺" : "按住问怎么写"))
                            .font(.system(size: 14, weight: .bold))
                            .lineLimit(1)
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 7)
                    .background(
                        (controller.isRecording ? Color(red: 0.043, green: 0.56, blue: 0.39) : greenDeep),
                        in: RoundedRectangle(cornerRadius: 11, style: .continuous)
                    )
                    .contentShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { val in
                                guard !controller.isBusy else { return }
                                if !controller.isRecording { controller.beginHoldToTalk() }
                                controller.updateHoldCancelZone(val.translation.height < -60)
                            }
                            .onEnded { _ in
                                controller.endHoldToTalk()
                            }
                    )
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .xiaoyaLiquidGlass(in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .task(id: playbackNonce) {
            await animateMiniMat()
        }
        .onChange(of: controller.currentChar?.char) { _, _ in
            playbackNonce &+= 1
        }
        .onDisappear {
            controller.endHoldToTalk(forceCancel: true)
        }
    }

    private func animateMiniMat() async {
        guard let glyph = activeGlyph, !glyph.outlines.isEmpty else { return }
        do {
            repeat {
                for idx in glyph.outlines.indices {
                    try Task.checkCancellation()
                    step = idx
                    strokeStart = .now
                    try await Task.sleep(for: .milliseconds(680))
                    strokeStart = nil
                    try await Task.sleep(for: .milliseconds(180))
                }
                try await Task.sleep(for: .milliseconds(1400))
            } while !Task.isCancelled
        } catch {}
    }
}
