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

// MARK: - Vector 米字格 & Compact Single-Row Stroke Strip

struct HanziWritingMatView: View {
    var glyph: HanziRenderedGlyph?
    var step: Int = 0
    var progress: CGFloat = 1
    var appearance: HanziDiagramAppearance = .light

    var body: some View {
        HanziVisualDiagramView(
            glyph: glyph,
            gridKind: .mi,
            mode: .strokeOrder(step: step, progress: progress),
            appearance: appearance
        )
    }
}

struct HanziCompactStepStripView: View {
    let glyph: HanziRenderedGlyph
    let active: Int
    var appearance: HanziDiagramAppearance = .light
    let onSelect: (Int) -> Void

    private let cellSide: CGFloat = 40

    var body: some View {
        let count = glyph.outlines.count
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 7) {
                    ForEach(0..<count, id: \.self) { index in
                        stepCell(index)
                            .id(index)
                    }
                }
                .padding(.horizontal, 2)
                .padding(.vertical, 2)
            }
            .onChange(of: active) { _, newValue in
                withAnimation(.easeInOut(duration: 0.2)) {
                    proxy.scrollTo(newValue, anchor: .center)
                }
            }
            .onChange(of: glyph.data.char) { _, _ in
                proxy.scrollTo(0, anchor: .leading)
            }
        }
        .frame(height: 62)
    }

    private func stepCell(_ index: Int) -> some View {
        let isActive = index == active
        let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)

        let activeFill: Color
        let inactiveFill: Color
        let activeBorder: Color
        let inactiveBorder: Color
        let activeLabel: Color
        let inactiveLabel: Color
        switch appearance {
        case .light:
            activeFill = Color(red: 0.902, green: 0.965, blue: 0.925)
            inactiveFill = Color(red: 0.973, green: 0.984, blue: 0.973)
            activeBorder = Color(red: 0.043, green: 0.431, blue: 0.310)
            inactiveBorder = Color(red: 0.812, green: 0.878, blue: 0.831)
            activeLabel = Color(red: 0.043, green: 0.431, blue: 0.310)
            inactiveLabel = XiaoyaPalette.secondaryInk
        case .darkImmersive:
            activeFill = Color(red: 0.13, green: 0.24, blue: 0.19)
            inactiveFill = Color(red: 0.095, green: 0.115, blue: 0.122)
            activeBorder = Color(red: 0.30, green: 0.85, blue: 0.60)
            inactiveBorder = Color.white.opacity(0.16)
            activeLabel = Color(red: 0.38, green: 0.90, blue: 0.66)
            inactiveLabel = Color.white.opacity(0.68)
        }

        return Button { onSelect(index) } label: {
            VStack(spacing: 3) {
                Canvas { ctx, _ in
                    glyph.paint(
                        ctx,
                        transform: HanziRenderedGlyph.transform(side: cellSide, inset: cellSide * 0.12),
                        active: index,
                        progress: 1,
                        appearance: appearance
                    )
                }
                .frame(width: cellSide, height: cellSide)
                .background(isActive ? activeFill : inactiveFill, in: shape)
                .overlay(
                    shape.strokeBorder(
                        isActive ? activeBorder : inactiveBorder,
                        lineWidth: isActive ? 1.8 : 1
                    )
                )

                Text("\(index + 1)")
                    .font(.system(size: 13, weight: isActive ? .bold : .medium, design: .rounded))
                    .foregroundStyle(isActive ? activeLabel : inactiveLabel)
                    .lineLimit(1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .xiaoyaPointerHover()
        .help("查看第 \(index + 1) 笔")
    }
}

/// Shared OS-level textbook Hanzi Detail Card (Pinyin + Radical/Strokes/Structure + Unified Structure Breakdown + Common Words + Tip).
/// Reused by both 「问生字 · 学笔顺」 (`NativeHanziOverlay`) and 「小芽语文」 (`ChineseStudyStrokeOverlay`).
struct HanziDetailCardView: View {
    let charData: HanziCharData?
    let glyph: HanziRenderedGlyph?
    let fallbackStatusText: String
    let isStatusError: Bool
    var onSpeakWord: ((String) -> Void)? = nil
    var accent: Color = Color(red: 0.14, green: 0.48, blue: 0.35)

    @State private var highlightMainStroke: Bool = false

    private var ink: Color { XiaoyaPalette.ink }
    private var muted: Color { XiaoyaPalette.secondaryInk }
    private let radicalDot = Color(red: 0.184, green: 0.569, blue: 0.424)
    private let secondaryDot = Color(red: 0.090, green: 0.231, blue: 0.196)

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
                let analysis = HanziGlyphRenderCache.shared.structureAnalysis(for: glyph)
                HStack(alignment: .center, spacing: 14) {
                    HanziVisualDiagramView(
                        glyph: glyph,
                        gridKind: .mi,
                        mode: .structure(
                            analysis: analysis,
                            showRegions: true,
                            showGuides: true,
                            highlightMainStroke: highlightMainStroke
                        )
                    )
                    .aspectRatio(1, contentMode: .fit)
                    .frame(minWidth: 116, idealWidth: 162, maxWidth: 170, minHeight: 116, idealHeight: 162, maxHeight: 170)

                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 10) {
                            ForEach(analysis.components) { comp in
                                HStack(spacing: 5) {
                                    Circle()
                                        .fill(comp.role == .radical ? radicalDot : secondaryDot)
                                        .frame(width: 8, height: 8)
                                    Text(comp.label)
                                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                                        .foregroundStyle(ink)
                                        .lineLimit(1)
                                }
                            }
                        }

                        if !analysis.ratioBadges.isEmpty {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 6) {
                                    ForEach(analysis.ratioBadges.prefix(2), id: \.self) { badge in
                                        Text(badge)
                                            .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                                            .foregroundStyle(accent)
                                            .lineLimit(1)
                                            .fixedSize(horizontal: true, vertical: false)
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 3)
                                            .background(accent.opacity(0.10), in: Capsule())
                                    }
                                }
                            }
                            .fixedSize(horizontal: false, vertical: true)
                        }

                        Text(analysis.teachingTip)
                            .font(.system(size: 14, weight: .regular))
                            .foregroundStyle(muted)
                            .lineLimit(3)
                            .fixedSize(horizontal: false, vertical: true)

                        Button {
                            withAnimation(.easeInOut(duration: 0.14)) {
                                highlightMainStroke.toggle()
                            }
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: highlightMainStroke ? "checkmark.circle.fill" : "circle")
                                    .font(.system(size: 13.5, weight: .semibold))
                                Text("高亮主笔")
                                    .font(.system(size: 14, weight: .medium, design: .rounded))
                            }
                            .foregroundStyle(highlightMainStroke ? XiaoyaAccentContrast(accent).onPaper : muted)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(
                                highlightMainStroke ? accent.opacity(0.10) : XiaoyaPalette.subtleSurface,
                                in: Capsule()
                            )
                            .overlay(
                                Capsule().strokeBorder(
                                    highlightMainStroke ? accent.opacity(0.35) : XiaoyaPalette.hairline,
                                    lineWidth: 0.8
                                )
                            )
                        }
                        .buttonStyle(.plain)
                        .xiaoyaPointerHover()
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Text("这里会展示语文课本同款「结构拆解与占格比例」")
                    .font(.system(size: 14, weight: .regular))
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
                isStatusError
                    ? fallbackStatusText
                    : ((charData?.tip.isEmpty == false) ? charData!.tip : fallbackStatusText)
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
    @ObservedObject var controller: HanziController
    @ObservedObject var windowManager: XiaoyaWindowManager
    let accent: Color
    let onClose: () -> Void

    @State private var step: Int = 0
    @State private var strokeStart: Date? = nil
    @State private var playbackNonce: Int = 0
    @State private var jumpStep: Int? = nil
    @State private var presentationToken: UUID? = nil
    @FocusState private var searchFocused: Bool

    private var ink: Color { XiaoyaPalette.ink }
    private var muted: Color { XiaoyaPalette.secondaryInk }
    private var brandAccent: Color { accent }

    private var activeGlyph: HanziRenderedGlyph? {
        controller.currentChar.map { HanziGlyphRenderCache.shared.glyph(for: $0) }
    }

    var body: some View {
        let geometrySpec = windowManager.descriptor(for: XiaoyaBuiltInAppID.hanziHelper)?.geometry
            ?? XiaoyaWindowGeometrySpec(
                defaultWidth: 1020,
                defaultHeight: 660,
                minWidth: 760,
                minHeight: 520,
                allowsResize: true,
                allowsFullscreen: false,
                allowsMinimize: false,
                usesSidebarByDefault: false
            )

        XiaoyaWindowShell(
            appId: XiaoyaBuiltInAppID.hanziHelper,
            title: "问生字",
            subtitle: "动态笔顺 · 结构拆解 · 常用组词",
            symbol: "character.book.closed",
            accent: brandAccent,
            geometrySpec: geometrySpec,
            isFullscreen: false,
            usePaperStage: true,
            stagePadding: 20,
            savedRect: windowManager.savedFrames[XiaoyaBuiltInAppID.hanziHelper],
            onCommitRect: { rect in
                windowManager.commitFrame(rect, forAppId: XiaoyaBuiltInAppID.hanziHelper)
            },
            onCenterReset: {
                windowManager.centerAndResetFrame(forAppId: XiaoyaBuiltInAppID.hanziHelper)
            },
            onClose: onClose,
            headerLeading: {
                headerSearchField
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
        .onExitCommand {
            onClose()
        }
        .task(id: playbackNonce) {
            await runStrokeAnimation()
        }
        .task(id: controller.currentChar.map { $0.char + ":" + $0.pinyin }) {
            await controller.improveCurrentWords()
        }
        .onChange(of: controller.currentChar?.char) { _, _ in
            replay(from: nil)
        }
        .onAppear {
            if presentationToken == nil {
                presentationToken = controller.registerPresentation()
            }
        }
        .onDisappear {
            if let token = presentationToken {
                presentationToken = nil
                controller.unregisterPresentation(token)
            }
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
                    let total = glyph.outlines.count
                    let currentIdx = min(max(step, 0), total - 1)

                    Text("「\(glyph.data.char)」")
                        .font(.custom("STKaiti", size: 20).weight(.bold))
                        .foregroundStyle(ink)

                    Text("第 \(currentIdx + 1) / \(total) 笔")
                        .font(.system(size: 15, weight: .medium, design: .monospaced))
                        .foregroundStyle(brandAccent)

                    Spacer(minLength: 4)

                    Button {
                        replay(from: nil)
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "arrow.counterclockwise")
                                .font(.system(size: 13.5, weight: .semibold))
                            Text("重播")
                        }
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: brandAccent, compact: true))
                    .help("从第 1 笔重新播放完整笔顺")

                    HStack(spacing: 4) {
                        stepNavButton(
                            systemImage: "chevron.left",
                            help: "上一笔",
                            disabled: currentIdx <= 0
                        ) {
                            replay(from: max(0, currentIdx - 1))
                        }

                        stepNavButton(
                            systemImage: "chevron.right",
                            help: "下一笔",
                            disabled: currentIdx >= total - 1
                        ) {
                            replay(from: min(total - 1, currentIdx + 1))
                        }
                    }
                } else {
                    Text("标准米字格")
                        .font(.system(size: 15, weight: .semibold, design: .rounded))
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
                        Button { replay(from: nil) } label: {
                            TimelineView(.animation(paused: strokeStart == nil)) { tick in
                                HanziWritingMatView(glyph: glyph, step: step, progress: strokeProgress(at: tick.date))
                            }
                        }
                        .buttonStyle(.plain)
                        .xiaoyaPointerHover()
                        .help("轻点米字格重新播放笔顺")
                    } else {
                        HanziWritingMatView()
                        VStack(spacing: 12) {
                            Text("有字不会写？")
                                .font(.system(size: 24, weight: .semibold, design: .rounded))
                                .foregroundStyle(ink)
                            Text("在顶部输入汉字或拼音，或按住右下角按钮问我")
                                .font(.system(size: 14))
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

            if let glyph = activeGlyph, !glyph.outlines.isEmpty {
                XiaoyaHairlineDivider()
                HanziCompactStepStripView(glyph: glyph, active: step) { idx in
                    replay(from: idx)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .xiaoyaPaperCard(cornerRadius: 20, padding: 18)
    }

    private func stepNavButton(
        systemImage: String,
        help: String,
        disabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(disabled ? XiaoyaPalette.tertiaryInk : ink)
                .frame(width: 30, height: 28)
                .background(XiaoyaPalette.subtleSurface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(XiaoyaPalette.hairline, lineWidth: 0.8)
                )
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .xiaoyaPointerHover(enabled: !disabled)
        .help(help)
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
                fallbackStatusText: controller.isStatusError ? controller.statusText : "轻点左侧米字格或下方笔顺条，可反复观看任意一笔写法",
                isStatusError: controller.isStatusError,
                accent: brandAccent
            )

            holdToTalkButton
        }
    }

    private var holdToTalkButton: some View {
        let title: String = {
            if controller.isBusy { return "正在识别并查找标准笔顺…" }
            if !controller.isRecording {
                return controller.isMousePTTReady ? "按住说话（支持鼠标语音键）" : "按住说话，问不会写的字"
            }
            return controller.isCancelZone ? "松开取消提问" : "松开立即查笔顺"
        }()
        let tint: Color = {
            if controller.isCancelZone { return XiaoyaPalette.statusCoral }
            return brandAccent
        }()

        return HStack(spacing: 8) {
            Image(systemName: "mic.fill")
                .font(.system(size: 15, weight: .semibold))
            Text(title)
                .font(.system(size: 15, weight: .semibold, design: .rounded))
        }
        .foregroundStyle(XiaoyaAccentContrast(tint).onFill)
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
        guard let glyph = activeGlyph, !glyph.outlines.isEmpty else { return }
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

    @Environment(\.xiaoyaDesktopStageActive) private var isDesktopStageActive
    @Environment(\.xiaoyaWidgetPrimaryInk) private var widgetPrimaryInk
    @Environment(\.xiaoyaWidgetSecondaryInk) private var widgetSecondaryInk
    @Environment(\.xiaoyaWidgetIsDarkGlass) private var isDarkGlass

    @State private var quickText: String = ""
    @State private var step: Int = 0
    @State private var strokeStart: Date? = nil
    @State private var playbackNonce: Int = 0

    private var ink: Color { widgetPrimaryInk }
    private var muted: Color { widgetSecondaryInk }
    private var greenDeep: Color { accent }
    private var innerSurfaceFill: Color { isDarkGlass ? Color.white.opacity(0.14) : Color.white.opacity(0.68) }
    private var chipSurfaceFill: Color { isDarkGlass ? Color.white.opacity(0.12) : Color.white.opacity(0.60) }

    private var activeGlyph: HanziRenderedGlyph? {
        controller.currentChar.map { HanziGlyphRenderCache.shared.glyph(for: $0) }
    }

    var body: some View {
        XiaoyaWidgetCardShell(surface: .glass) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "character.book.closed.fill")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(greenDeep)
                    Text("问生字")
                        .font(XiaoyaType.rounded(16, weight: .bold))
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
                            .background(chipSurfaceFill, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .xiaoyaPointerHover()
                    .help("展开完整分步笔顺浮层")
                }

                HStack(spacing: 10) {
                    ZStack {
                        if let glyph = activeGlyph {
                            Button {
                                playbackNonce &+= 1
                            } label: {
                                TimelineView(.animation(paused: strokeStart == nil || !isDesktopStageActive)) { tick in
                                    let prog: CGFloat = strokeStart.map {
                                        let t = min(1, max(0, tick.date.timeIntervalSince($0) / 0.68))
                                        return 0.5 - 0.5 * cos(.pi * t)
                                    } ?? 1
                                    HanziWritingMatView(glyph: glyph, step: step, progress: prog)
                                }
                            }
                            .buttonStyle(.plain)
                            .xiaoyaPointerHover()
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
                            .xiaoyaPointerHover()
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
                                    .foregroundStyle(isDarkGlass ? greenDeep : XiaoyaAccentContrast(greenDeep).onPaper)
                            }
                            .buttonStyle(.plain)
                            .xiaoyaPointerHover()
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(innerSurfaceFill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                        HStack(spacing: 4) {
                            ForEach(controller.recentChars.prefix(4), id: \.self) { ch in
                                let isCur = controller.currentChar?.char == ch
                                Button(ch) {
                                    controller.queryInput = ch
                                    controller.lookupText(ch)
                                }
                                .buttonStyle(.plain)
                                .xiaoyaPointerHover()
                                .font(.system(size: 15, weight: .bold))
                                .foregroundStyle(isCur ? XiaoyaAccentContrast(greenDeep).onFill : ink)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 4)
                                .background(isCur ? greenDeep : chipSurfaceFill, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            }
                        }

                        if controller.isStatusError {
                            Text(controller.statusText)
                                .font(.system(size: 13.5))
                                .foregroundStyle(XiaoyaPalette.statusAmber)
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
                        .foregroundStyle(controller.isRecording ? .white : XiaoyaAccentContrast(greenDeep).onFill)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7)
                        .background(
                            (controller.isRecording ? XiaoyaPalette.statusAmber : greenDeep),
                            in: RoundedRectangle(cornerRadius: 11, style: .continuous)
                        )
                        .contentShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                        .xiaoyaPointerHover()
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
        }
        .task(id: "\(playbackNonce)-\(isDesktopStageActive)") {
            guard isDesktopStageActive else {
                strokeStart = nil
                return
            }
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
