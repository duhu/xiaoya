import AppKit
import SwiftUI
import XiaoyaCore

// MARK: - Vector 米字格 & Textbook Step-by-Step Grid Views

struct HanziWritingMatView: View {
    var glyph: HanziRenderedGlyph?
    var step: Int = 0
    var progress: CGFloat = 1

    var body: some View {
        Canvas { context, size in
            let side = min(size.width, size.height)
            let inset = side * 0.03
            let far = side - inset
            let center = side * 0.5
            let outline = Path(roundedRect: CGRect(x: 1, y: 1, width: side - 2, height: side - 2), cornerRadius: side * 0.065)
            context.fill(outline, with: .color(Color(red: 0.992, green: 0.996, blue: 0.984)))
            let guides = Path { p in
                p.move(to: CGPoint(x: inset, y: center)); p.addLine(to: CGPoint(x: far, y: center))
                p.move(to: CGPoint(x: center, y: inset)); p.addLine(to: CGPoint(x: center, y: far))
                p.move(to: CGPoint(x: inset, y: inset)); p.addLine(to: CGPoint(x: far, y: far))
                p.move(to: CGPoint(x: far, y: inset)); p.addLine(to: CGPoint(x: inset, y: far))
            }
            context.stroke(
                guides,
                with: .color(Color(red: 0.824, green: 0.890, blue: 0.835)),
                style: StrokeStyle(lineWidth: max(1, side * 0.0045), dash: [side * 0.022, side * 0.018])
            )
            context.stroke(
                outline,
                with: .color(Color(red: 0.710, green: 0.808, blue: 0.725)),
                lineWidth: max(1.4, side * 0.006)
            )
            glyph?.paint(
                context,
                transform: HanziRenderedGlyph.transform(side: side, inset: side * 0.08),
                active: step,
                progress: progress
            )
        }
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

    private let ink = Color(red: 0.078, green: 0.208, blue: 0.176)
    private let muted = Color(red: 0.357, green: 0.455, blue: 0.412)
    private let greenDeep = Color(red: 0.043, green: 0.431, blue: 0.310)

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(charData.map { $0.pinyin.isEmpty ? $0.char : $0.pinyin } ?? "—")
                    .font(.system(size: 34, weight: .bold, design: .rounded))
                    .foregroundStyle(greenDeep)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text(charData?.metadataSummary ?? "部首 · 笔画 · 结构")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(ink.opacity(0.82))
                    .lineLimit(1)
            }

            Divider()

            if let glyph, !glyph.outlines.isEmpty {
                HanziStepGridView(glyph: glyph, active: step) { idx in
                    onSelectStep(idx)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Text("这里会展示语文课本同款「分步笔顺图解」")
                    .font(.system(size: 14.5, weight: .medium))
                    .foregroundStyle(muted)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            Divider()

            if let item = charData {
                VStack(alignment: .leading, spacing: 6) {
                    Text("小学常用组词")
                        .font(.system(size: 12.5, weight: .bold))
                        .foregroundStyle(muted)
                    if item.words.isEmpty {
                        Text("暂未收录小学常用组词")
                            .font(.system(size: 12.5))
                            .foregroundStyle(muted)
                    } else {
                        HStack(spacing: 8) {
                            ForEach(item.words.prefix(4), id: \.self) { word in
                                if let onSpeakWord {
                                    Button {
                                        onSpeakWord(word)
                                    } label: {
                                        Text(word)
                                            .font(.system(size: 15, weight: .bold))
                                            .foregroundStyle(greenDeep)
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 6)
                                            .frame(maxWidth: .infinity)
                                            .background(Color(red: 0.894, green: 0.953, blue: 0.914), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                                    }
                                    .buttonStyle(.plain)
                                    .xiaoyaPointerHover()
                                    .help("点一下听「\(word)」读音")
                                } else {
                                    Text(word)
                                        .font(.system(size: 15, weight: .bold))
                                        .foregroundStyle(greenDeep)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 6)
                                        .frame(maxWidth: .infinity)
                                        .background(Color(red: 0.894, green: 0.953, blue: 0.914), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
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
            .font(.system(size: 12.5, weight: .medium))
            .foregroundStyle(isStatusError ? Color(red: 0.78, green: 0.35, blue: 0.12) : muted)
            .lineLimit(2)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.white.opacity(0.88), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(Color.white.opacity(0.9), lineWidth: 1))
    }
}

// MARK: - Full Floating Liquid Glass Overlay: 「问生字 · 学笔顺」

@MainActor
struct NativeHanziOverlay: View {
    @ObservedObject var controller: HanziController
    let accent: Color
    let onClose: () -> Void

    @State private var step: Int = 0
    @State private var strokeStart: Date? = nil
    @State private var playbackNonce: Int = 0
    @State private var jumpStep: Int? = nil
    @FocusState private var searchFocused: Bool

    private let ink = Color(red: 0.078, green: 0.208, blue: 0.176)
    private let muted = Color(red: 0.357, green: 0.455, blue: 0.412)
    private let greenDeep = Color(red: 0.043, green: 0.431, blue: 0.310)

    private var activeGlyph: HanziRenderedGlyph? {
        controller.currentChar.map(HanziRenderedGlyph.init)
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.24)
                .ignoresSafeArea()
                .onTapGesture { onClose() }

            VStack(spacing: 12) {
                headerBar

                HStack(alignment: .top, spacing: 16) {
                    leftMatColumn
                        .frame(maxWidth: .infinity)
                    rightInfoColumn
                        .frame(maxWidth: .infinity)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .padding(18)
            .frame(maxWidth: 1020, maxHeight: 680)
            .xiaoyaLiquidGlass(in: RoundedRectangle(cornerRadius: 26, style: .continuous))
            .shadow(color: .black.opacity(0.22), radius: 26, y: 10)
            .padding(.horizontal, 24)
            .padding(.vertical, 24)
            .overlay {
                if controller.isRecording {
                    listeningOverlay
                        .allowsHitTesting(false)
                        .transition(.opacity)
                }
            }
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
        .onDisappear {
            controller.endHoldToTalk(forceCancel: true)
        }
    }

    private var headerBar: some View {
        HStack(spacing: 12) {
            HStack(spacing: 9) {
                ZStack {
                    Circle()
                        .fill(Color(red: 0.886, green: 0.961, blue: 0.918))
                        .frame(width: 34, height: 34)
                    Image(systemName: "character.book.closed.fill")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(greenDeep)
                }
                Text("问生字 · 学笔顺")
                    .font(.system(size: 17.5, weight: .bold))
                    .foregroundStyle(ink)
            }

            Spacer(minLength: 10)

            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(muted)
                    .frame(width: 32, height: 32)
                    .background(Color.white.opacity(0.60), in: Circle())
            }
            .buttonStyle(.plain)
            .help("关闭问生字")
        }
    }

    private var leftMatColumn: some View {
        VStack(spacing: 12) {
            let stepTitle: String = {
                guard let glyph = activeGlyph, !glyph.outlines.isEmpty else {
                    return "输入汉字/拼音，或按住右下角按钮说话"
                }
                return "「\(glyph.data.char)」   第 \(min(step + 1, glyph.outlines.count)) / \(glyph.outlines.count) 笔"
            }()

            Text(stepTitle)
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(greenDeep)
                .lineLimit(1)
                .frame(maxWidth: .infinity)
                .frame(height: 42)
                .background(Color(red: 0.890, green: 0.957, blue: 0.910), in: RoundedRectangle(cornerRadius: 21, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 21, style: .continuous).stroke(greenDeep.opacity(0.16), lineWidth: 1))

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
                        .help("轻点米字格重新播放笔顺")
                    } else {
                        HanziWritingMatView()
                        VStack(spacing: 12) {
                            Text("有字不会写？")
                                .font(.system(size: 28, weight: .bold))
                                .foregroundStyle(ink)
                            Text("直接打字、输拼音，或按住右下角按钮问我：")
                                .font(.system(size: 14.5, weight: .medium))
                                .foregroundStyle(muted)
                                .padding(.bottom, 4)
                            examplePill("蝴蝶的蝶怎么写")
                            examplePill("温暖两个字怎么写")
                        }
                        .padding(18)
                    }
                }
                .frame(width: side, height: side)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private func examplePill(_ text: String) -> some View {
        Button {
            controller.queryInput = text
            controller.lookupText(text)
        } label: {
            Text("「\(text)？」")
                .font(.system(size: 15.5, weight: .bold))
                .foregroundStyle(greenDeep)
                .padding(.horizontal, 20)
                .padding(.vertical, 10)
                .background(Color(red: 0.910, green: 0.969, blue: 0.925), in: Capsule())
                .overlay(Capsule().stroke(greenDeep.opacity(0.18), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private var rightInfoColumn: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(muted)
                TextField("输入汉字、词语或拼音（如 蝴蝶的蝶 / die）回车查笔顺", text: $controller.queryInput)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13.5, weight: .medium))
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
                            .foregroundStyle(muted.opacity(0.7))
                    }
                    .buttonStyle(.plain)
                }
                Button("查字") {
                    controller.lookupText(controller.queryInput)
                }
                .buttonStyle(.plain)
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(.white)
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
                .background(greenDeep, in: Capsule())
                .disabled(controller.isBusy || controller.queryInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .padding(.horizontal, 14)
            .frame(height: 42)
            .background(Color.white.opacity(0.68), in: RoundedRectangle(cornerRadius: 21, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 21, style: .continuous).stroke(Color.white.opacity(0.75), lineWidth: 1))

            HStack(spacing: 8) {
                if let chars = controller.lastResult?.chars, !chars.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(Array(chars.enumerated()), id: \.offset) { idx, item in
                                let active = idx == controller.selectedIndex
                                Button {
                                    controller.selectedIndex = idx
                                    replay(from: nil)
                                } label: {
                                    Text(item.pinyin.isEmpty ? item.char : "\(item.char) \(item.pinyin)")
                                        .font(.system(size: 15, weight: .bold))
                                        .foregroundStyle(active ? .white : ink)
                                        .padding(.horizontal, 14)
                                        .padding(.vertical, 6)
                                        .background(active ? greenDeep : Color.white.opacity(0.72), in: Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                } else {
                    Text(controller.statusText)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(controller.isStatusError ? Color(red: 0.78, green: 0.35, blue: 0.12) : muted)
                        .lineLimit(1)
                    Spacer()
                }
            }
            .frame(height: 36)

            HanziDetailCardView(
                charData: controller.currentChar,
                glyph: activeGlyph,
                step: step,
                fallbackStatusText: controller.statusText,
                isStatusError: controller.isStatusError,
                onSelectStep: { idx in replay(from: idx) }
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
            if controller.isBusy { return Color(red: 0.043, green: 0.494, blue: 0.639) }
            if controller.isCancelZone { return Color(red: 0.788, green: 0.259, blue: 0.114) }
            return controller.isRecording ? Color(red: 0.043, green: 0.439, blue: 0.314) : greenDeep
        }()

        return HStack(spacing: 10) {
            Image(systemName: "mic.fill")
                .font(.system(size: 18, weight: .bold))
            Text(title)
                .font(.system(size: 16.5, weight: .bold))
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity)
        .frame(height: 54)
        .background(
            LinearGradient(colors: [tint.opacity(0.90), tint], startPoint: .top, endPoint: .bottom),
            in: RoundedRectangle(cornerRadius: 18, style: .continuous)
        )
        .shadow(color: tint.opacity(0.22), radius: 8, y: 3)
        .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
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

    @State private var quickText: String = ""
    @State private var step: Int = 0
    @State private var strokeStart: Date? = nil
    @State private var playbackNonce: Int = 0

    private let ink = Color(red: 0.078, green: 0.208, blue: 0.176)
    private let muted = Color(red: 0.357, green: 0.455, blue: 0.412)
    private let greenDeep = Color(red: 0.043, green: 0.431, blue: 0.310)

    private var activeGlyph: HanziRenderedGlyph? {
        controller.currentChar.map(HanziRenderedGlyph.init)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "character.book.closed.fill")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(greenDeep)
                Text("问生字")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(ink)
                if let ch = controller.currentChar {
                    Text("\(ch.pinyin) · \(ch.strokeCount)画")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(greenDeep)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                Button(action: onExpandFullOverlay) {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 10.5, weight: .bold))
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
                            .font(.system(size: 12, weight: .medium))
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
                            .font(.system(size: 12.5, weight: .bold))
                            .foregroundStyle(isCur ? .white : ink)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 4)
                            .background(isCur ? greenDeep : Color.white.opacity(0.60), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                    }

                    if controller.isStatusError {
                        Text(controller.statusText)
                            .font(.system(size: 10.5))
                            .foregroundStyle(Color(red: 0.78, green: 0.35, blue: 0.12))
                            .lineLimit(3)
                            .help(controller.statusText)
                    }

                    Spacer(minLength: 0)

                    HStack(spacing: 5) {
                        Image(systemName: "mic.fill")
                            .font(.system(size: 11.5, weight: .bold))
                        Text(controller.isBusy ? "识别中…" : (controller.isRecording ? "松手查笔顺" : "按住问怎么写"))
                            .font(.system(size: 11.5, weight: .bold))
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
