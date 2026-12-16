import AppKit
import SwiftUI
import XiaoyaCore
import XiaoyaPlatform

/// Normalized bounding box overlay item rendered on top of the scanned photo.
struct ChinesePhotoCalloutPin: Identifiable, Equatable {
    enum Kind: Equatable {
        case deduction
        case goodChar
        case fixChar
        case wrongWord
    }

    static func circledNumber(_ index: Int) -> String {
        let symbols = ["①", "②", "③", "④", "⑤", "⑥", "⑦", "⑧", "⑨", "⑩"]
        if index >= 1 && index <= symbols.count {
            return symbols[index - 1]
        }
        return "#\(index)"
    }

    let id: String
    let label: String
    let kind: Kind
    let rect: CGRect // normalized 0...1 (x, y, width, height)

    static func normalizedRect(from bbox: [Double]?) -> CGRect? {
        guard let b = bbox, b.count == 4, b.allSatisfy(\.isFinite) else { return nil }
        let x = max(0, min(1, b[0]))
        let y = max(0, min(1, b[1]))
        let w = max(0, min(1 - x, b[2]))
        let h = max(0, min(1 - y, b[3]))
        guard w >= 0.01, h >= 0.01 else { return nil }
        return CGRect(x: x, y: y, width: w, height: h)
    }
}

/// Interactive zoomable & pannable photo stage:
/// - Smooth zoom (0.6x...4.0x) via buttons, trackpad pinch, or double-click
/// - Drag-to-pan when zoomed in
/// - Lockstep normalized bounding-box overlays (good chars, fix char, wrong dictation words)
/// - Animated scanning laser sweep + 4-step visual inspection pills
struct ChinesePhotoScanStageView: View {
    let state: ChineseAIGradingVisualState
    let brandGreen: Color
    let ink: Color
    let muted: Color
    @Binding var highlightedPinId: String?
    var onRetake: (() -> Void)? = nil

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var zoomScale: CGFloat = 1.0
    @State private var gestureZoom: CGFloat = 1.0
    @State private var panOffset: CGSize = .zero
    @State private var dragStartOffset: CGSize = .zero
    @State private var isDragging: Bool = false
    @State private var showDeductionPins: Bool = true
    @State private var showAllPins: Bool = false
    @State private var currentPageIndex: Int = 0
    @State private var cachedImage: NSImage? = nil

    private var pagesData: [Data] {
        if !state.pageImages.isEmpty { return state.pageImages }
        return state.imageData.map { [$0] } ?? []
    }

    private var safePageIndex: Int {
        min(max(0, currentPageIndex), max(0, pagesData.count - 1))
    }

    private func wrongCount(onPage index: Int) -> Int {
        if state.mode == .gradeRecitation {
            return state.gradedRecitationItems.filter { item in
                guard item.isWrong && item.errorType != "missing" else { return false }
                if pagesData.count > 1 {
                    return item.pageIndex == index
                }
                return true
            }.count
        }
        return state.gradedWords.filter { item in
            guard item.isWrong && item.errorType != "missing" else { return false }
            if pagesData.count > 1 {
                return item.pageIndex == index
            }
            return true
        }.count
    }

    private var missingWordCount: Int {
        if state.mode == .gradeRecitation {
            return state.gradedRecitationItems.filter { $0.isWrong && $0.errorType == "missing" }.count
        }
        return state.gradedWords.filter { $0.isWrong && $0.errorType == "missing" }.count
    }

    private var deductionPins: [ChinesePhotoCalloutPin] {
        calloutPins.filter { $0.kind == .deduction }
    }

    private var visiblePins: [ChinesePhotoCalloutPin] {
        if showAllPins { return calloutPins }
        var pins: [ChinesePhotoCalloutPin] = []
        if showDeductionPins {
            pins.append(contentsOf: deductionPins)
        }
        if let activeId = highlightedPinId,
           let hit = calloutPins.first(where: { $0.id == activeId }),
           !pins.contains(where: { $0.id == hit.id }) {
            pins.append(hit)
        }
        return pins
    }

    private var effectiveZoom: CGFloat {
        max(0.6, min(4.0, zoomScale * gestureZoom))
    }

    private var calloutPins: [ChinesePhotoCalloutPin] {
        var pins: [ChinesePhotoCalloutPin] = []
        switch state.mode {
        case .scoreHandwriting:
            for ann in state.deductionAnnotations {
                if let rect = ChinesePhotoCalloutPin.normalizedRect(from: ann.bbox) {
                    let num = ChinesePhotoCalloutPin.circledNumber(ann.index)
                    let suffix = ann.label.isEmpty ? "" : " \(ann.label.prefix(2))"
                    pins.append(.init(id: ann.id, label: "\(num)\(suffix)", kind: .deduction, rect: rect))
                }
            }
            for (idx, best) in state.bestChars.prefix(3).enumerated() {
                if let rect = ChinesePhotoCalloutPin.normalizedRect(from: best.bbox), !best.char.isEmpty {
                    pins.append(.init(id: "best-\(idx)-\(best.char)", label: best.char, kind: .goodChar, rect: rect))
                }
            }
            if let fix = state.fixChar, !fix.char.isEmpty,
               let rect = ChinesePhotoCalloutPin.normalizedRect(from: fix.bbox) {
                pins.append(.init(id: "fix-\(fix.char)", label: "改·\(fix.char)", kind: .fixChar, rect: rect))
            }
        case .gradeDictation:
            for item in state.gradedWords where item.isWrong && (item.pageIndex ?? 0) == safePageIndex {
                if let rect = ChinesePhotoCalloutPin.normalizedRect(from: item.bbox) {
                    pins.append(.init(id: "word-\(item.text)", label: String(XiaoyaTextSanitizer.clean(item.text).prefix(10)), kind: .wrongWord, rect: rect))
                }
            }
        case .gradeRecitation:
            for item in state.gradedRecitationItems where item.isWrong && (item.pageIndex ?? 0) == safePageIndex {
                if let rect = ChinesePhotoCalloutPin.normalizedRect(from: item.bbox) {
                    let pinLabel = item.label.isEmpty ? item.id : item.label
                    pins.append(.init(id: "rec-\(item.id)", label: String(XiaoyaTextSanitizer.clean(pinLabel).prefix(10)), kind: .wrongWord, rect: rect))
                }
            }
        case .extractWords:
            break
        }
        return pins
    }

    private var inspectionSteps: [(label: String, icon: String, done: Bool)] {
        switch state.mode {
        case .scoreHandwriting:
            let hasScores = state.dimensions.contains(where: { $0.score != nil })
            let hasComments = state.dimensions.contains(where: { !$0.comment.isEmpty })
            return [
                ("剥离红笔", "wand.and.stars", state.progress >= 0.35 || state.isComplete),
                ("占格边界", "square.grid.2x2", hasScores || state.isComplete),
                ("结构主笔", "rectangle.split.2x1", hasComments || state.isComplete),
                ("精准挑字", "target", state.fixChar != nil || state.isComplete),
            ]
        case .gradeDictation:
            return [
                ("卷面扫描", "viewfinder", state.progress >= 0.25 || state.isComplete),
                ("逐题核对", "text.badge.checkmark", !state.gradedWords.isEmpty || state.isComplete),
                ("错因定位", "exclamationmark.bubble", state.isComplete),
            ]
        case .gradeRecitation:
            return [
                ("卷面扫描", "viewfinder", state.progress >= 0.25 || state.isComplete),
                ("诗文逐字核对", "text.badge.checkmark", state.gradedRecitationItems.contains(where: { $0.section == "body" }) || state.isComplete),
                ("注释严格核对", "exclamationmark.bubble", state.isComplete),
            ]
        case .extractWords:
            return [
                ("页面扫描", "viewfinder", state.progress >= 0.3 || state.isComplete),
                ("词语提取", "text.magnifyingglass", !state.extractedCandidates.isEmpty || state.isComplete),
            ]
        }
    }

    var body: some View {
        VStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(Color(red: 0.08, green: 0.11, blue: 0.10))

                if let nsImage = cachedImage {
                    GeometryReader { geo in
                        let fitted = aspectFitRect(imageSize: nsImage.size, in: geo.size)
                        ZStack(alignment: .topLeading) {
                            ZStack(alignment: .topLeading) {
                                Image(nsImage: nsImage)
                                    .resizable()
                                    .aspectRatio(contentMode: .fit)
                                    .frame(width: geo.size.width, height: geo.size.height)

                                // Direct red-box numbered deduction overlays (on by default) + on-demand callout highlights
                                ForEach(visiblePins) { pin in
                                    let box = CGRect(
                                        x: fitted.minX + pin.rect.minX * fitted.width,
                                        y: fitted.minY + pin.rect.minY * fitted.height,
                                        width: max(24, pin.rect.width * fitted.width),
                                        height: max(24, pin.rect.height * fitted.height)
                                    )
                                    let color: Color = {
                                        switch pin.kind {
                                        case .deduction: return Color(red: 0.90, green: 0.22, blue: 0.20)
                                        case .goodChar: return brandGreen
                                        case .fixChar: return Color.orange
                                        case .wrongWord: return Color.red
                                        }
                                    }()
                                    let isFocused = highlightedPinId == pin.id
                                    let isDeduction = pin.kind == .deduction
                                    ZStack(alignment: isDeduction ? .topLeading : .bottomTrailing) {
                                        RoundedRectangle(cornerRadius: isDeduction ? 5 : 6, style: .continuous)
                                            .fill(color.opacity(isFocused ? 0.20 : (isDeduction ? 0.06 : 0.08)))
                                            .overlay(
                                                RoundedRectangle(cornerRadius: isDeduction ? 5 : 6, style: .continuous)
                                                    .stroke(
                                                        color.opacity(isFocused ? 1.0 : 0.92),
                                                        style: StrokeStyle(
                                                            lineWidth: (isFocused ? 2.5 : (isDeduction ? 1.8 : 1.5)) / max(1, effectiveZoom * 0.7),
                                                            dash: pin.kind == .fixChar ? [5, 3] : []
                                                        )
                                                    )
                                            )
                                            .frame(width: box.width, height: box.height)
                                        Text(pin.label)
                                            .font(.system(size: max(13, (isDeduction ? 14.0 : 13.5) / max(1, effectiveZoom * 0.6)), weight: .bold, design: .rounded))
                                            .foregroundStyle(.white)
                                            .padding(.horizontal, isDeduction ? 6 : 5.5)
                                            .padding(.vertical, 2)
                                            .background(color.opacity(isFocused ? 0.98 : 0.90), in: Capsule())
                                            .shadow(color: Color.black.opacity(0.28), radius: 2, y: 1)
                                            .offset(x: isDeduction ? -4 : 6, y: isDeduction ? -14 : 14)
                                    }
                                    .position(x: box.midX, y: box.midY)
                                    .onTapGesture {
                                        withAnimation(.easeInOut(duration: 0.16)) {
                                            highlightedPinId = (highlightedPinId == pin.id) ? nil : pin.id
                                        }
                                    }
                                    .transition(.scale.combined(with: .opacity))
                                }
                            }
                            .scaleEffect(effectiveZoom, anchor: .center)
                            .offset(panOffset)

                            if state.isScanning && !reduceMotion {
                                TimelineView(.animation) { context in
                                    let phase = (context.date.timeIntervalSinceReferenceDate * 0.58).truncatingRemainder(dividingBy: 2.0)
                                    let normalizedY = phase <= 1.0 ? phase : (2.0 - phase)
                                    let beamY = geo.size.height * normalizedY
                                    ZStack {
                                        LinearGradient(
                                            colors: [
                                                brandGreen.opacity(0.0),
                                                brandGreen.opacity(0.24),
                                                brandGreen.opacity(0.75),
                                                brandGreen.opacity(0.16),
                                                brandGreen.opacity(0.0),
                                            ],
                                            startPoint: .top,
                                            endPoint: .bottom
                                        )
                                        .frame(height: 58)
                                        .position(x: geo.size.width / 2, y: beamY)

                                        Rectangle()
                                            .fill(brandGreen.opacity(0.95))
                                            .frame(width: geo.size.width, height: 2)
                                            .shadow(color: brandGreen.opacity(0.85), radius: 6, y: 0)
                                            .position(x: geo.size.width / 2, y: beamY)
                                    }
                                }
                                .allowsHitTesting(false)
                            }

                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .strokeBorder(
                                    state.isScanning ? brandGreen.opacity(0.55) : (state.isComplete ? brandGreen.opacity(0.32) : Color.white.opacity(0.14)),
                                    style: StrokeStyle(lineWidth: 1.4, dash: state.isScanning ? [7, 5] : [])
                                )
                                .padding(8)
                                .allowsHitTesting(false)
                        }
                        .contentShape(Rectangle())
                        .gesture(
                            DragGesture(minimumDistance: 3)
                                .onChanged { value in
                                    guard effectiveZoom > 1.01 else { return }
                                    if !isDragging {
                                        isDragging = true
                                        dragStartOffset = panOffset
                                    }
                                    let limitX = geo.size.width * (effectiveZoom - 1) * 0.55
                                    let limitY = geo.size.height * (effectiveZoom - 1) * 0.55
                                    let nextX = max(-limitX, min(limitX, dragStartOffset.width + value.translation.width))
                                    let nextY = max(-limitY, min(limitY, dragStartOffset.height + value.translation.height))
                                    panOffset = CGSize(width: nextX, height: nextY)
                                }
                                .onEnded { _ in
                                    isDragging = false
                                }
                        )
                        .simultaneousGesture(
                            MagnificationGesture()
                                .onChanged { value in
                                    gestureZoom = value
                                }
                                .onEnded { value in
                                    zoomScale = max(0.6, min(4.0, zoomScale * value))
                                    gestureZoom = 1.0
                                    if zoomScale <= 1.02 {
                                        withAnimation(.easeOut(duration: 0.2)) { panOffset = .zero }
                                    }
                                }
                        )
                        .onTapGesture(count: 2) {
                            withAnimation(.spring(response: 0.3, dampingFraction: 0.82)) {
                                if zoomScale > 1.15 {
                                    zoomScale = 1.0
                                    panOffset = .zero
                                } else {
                                    zoomScale = 2.2
                                }
                            }
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                } else {
                    VStack(spacing: 8) {
                        Image(systemName: "doc.viewfinder")
                            .font(.system(size: 36))
                            .foregroundStyle(.white.opacity(0.55))
                        Text("照片预览")
                            .font(.system(size: 13))
                            .foregroundStyle(.white.opacity(0.65))
                    }
                }

                // Floating Liquid-Glass Zoom & Status HUD (matches ExamStudioStageView style)
                VStack {
                    HStack {
                        HStack(spacing: 6) {
                            if state.isScanning {
                                ProgressView().controlSize(.small).tint(.white)
                            } else {
                                Image(systemName: state.errorMessage == nil ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(state.errorMessage == nil ? brandGreen : Color.orange)
                            }
                            Text(state.isScanning ? "扫描分析中…" : "双击放大 · 拖拽平移")
                                .font(.system(size: 14, weight: .semibold, design: .rounded))
                                .foregroundStyle(.white)
                        }
                        .padding(.horizontal, 11)
                        .padding(.vertical, 5.5)
                        .background(Color.black.opacity(0.62), in: Capsule())

                        Spacer()

                        if !deductionPins.isEmpty && !state.isScanning {
                            Button {
                                withAnimation(.easeInOut(duration: 0.18)) {
                                    showDeductionPins.toggle()
                                    if !showDeductionPins && !showAllPins {
                                        highlightedPinId = nil
                                    }
                                }
                            } label: {
                                Label(
                                    showDeductionPins ? "隐藏红框（\(deductionPins.count)）" : "显示扣分红框（\(deductionPins.count)）",
                                    systemImage: showDeductionPins ? "eye.slash" : "exclamationmark.square"
                                )
                                .font(.system(size: 14, weight: .semibold, design: .rounded))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5.5)
                                .background(
                                    showDeductionPins ? Color(red: 0.86, green: 0.24, blue: 0.22).opacity(0.90) : Color.black.opacity(0.62),
                                    in: Capsule()
                                )
                            }
                            .buttonStyle(.plain)
                            .xiaoyaPointerHover()
                        }

                        if !calloutPins.isEmpty && !state.isScanning {
                            Button {
                                withAnimation(.easeInOut(duration: 0.18)) {
                                    showAllPins.toggle()
                                    if !showAllPins { highlightedPinId = nil }
                                }
                            } label: {
                                Label(showAllPins ? "隐藏全部标框" : "全部标框（\(calloutPins.count)）", systemImage: showAllPins ? "eye.slash" : "viewfinder")
                                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                                    .foregroundStyle(showAllPins ? XiaoyaAccentContrast(brandGreen).onFill : .white)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5.5)
                                    .background(showAllPins ? brandGreen.opacity(0.88) : Color.black.opacity(0.62), in: Capsule())
                            }
                            .buttonStyle(.plain)
                            .xiaoyaPointerHover()
                        }

                        if let onRetake, !state.isScanning {
                            Button(action: onRetake) {
                                Label("重拍 / 换图", systemImage: "arrow.triangle.2.circlepath.camera")
                                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5.5)
                                    .background(Color.black.opacity(0.62), in: Capsule())
                            }
                            .buttonStyle(.plain)
                            .xiaoyaPointerHover()
                        }
                    }
                    .padding(14)

                    Spacer()

                    // Bottom Zoom Controls HUD
                    HStack(spacing: 6) {
                        hudZoomButton(symbol: "minus.magnifyingglass") {
                            adjustZoom(by: -0.35)
                        }
                        Text("\(Int((effectiveZoom * 100).rounded()))%")
                            .font(.system(size: 14, weight: .bold, design: .monospaced))
                            .foregroundStyle(.white)
                            .frame(minWidth: 42)
                        hudZoomButton(symbol: "plus.magnifyingglass") {
                            adjustZoom(by: 0.35)
                        }
                        Divider()
                            .frame(height: 14)
                            .background(Color.white.opacity(0.28))
                        Button {
                            withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                                zoomScale = 1.0
                                panOffset = .zero
                            }
                        } label: {
                            Text("适应")
                                .font(.system(size: 14, weight: .semibold, design: .rounded))
                                .foregroundStyle(.white.opacity(0.92))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                        }
                        .buttonStyle(.plain)
                        .xiaoyaPointerHover()

                        Button {
                            withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                                zoomScale = 2.0
                            }
                        } label: {
                            Text("200%")
                                .font(.system(size: 14, weight: .semibold, design: .rounded))
                                .foregroundStyle(.white.opacity(0.92))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                        }
                        .buttonStyle(.plain)
                        .xiaoyaPointerHover()
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color.black.opacity(0.66), in: Capsule())
                    .overlay(Capsule().stroke(Color.white.opacity(0.18), lineWidth: 1))
                    .padding(.bottom, 12)
                }
            }
            .frame(maxHeight: .infinity)

            if pagesData.count > 1 {
                HStack(spacing: 8) {
                    ForEach(Array(pagesData.indices), id: \.self) { idx in
                        let selected = idx == safePageIndex
                        let wrongs = wrongCount(onPage: idx)
                        Button {
                            withAnimation(.easeInOut(duration: 0.16)) {
                                currentPageIndex = idx
                                zoomScale = 1.0
                                panOffset = .zero
                            }
                        } label: {
                            HStack(spacing: 6) {
                                Text("第 \(idx + 1) 页")
                                    .font(.system(size: 14, weight: .bold, design: .rounded))
                                if wrongs > 0 {
                                    Text("错 \(wrongs)")
                                        .font(.system(size: 13, weight: .bold, design: .rounded))
                                        .foregroundStyle(selected ? XiaoyaAccentContrast(brandGreen).onFill : Color.red)
                                }
                            }
                            .foregroundStyle(selected ? XiaoyaAccentContrast(brandGreen).onFill : ink)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(selected ? brandGreen : Color.white.opacity(0.92), in: Capsule())
                            .overlay(
                                Capsule().stroke(selected ? brandGreen : ink.opacity(0.10), lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)
                        .xiaoyaPointerHover()
                    }
                    Spacer(minLength: 0)
                    if missingWordCount > 0 {
                        Text("漏写 \(missingWordCount)")
                            .font(.system(size: 13.5, weight: .bold, design: .rounded))
                            .foregroundStyle(Color.orange)
                    }
                    Text("共 \(pagesData.count) 页")
                        .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(muted)
                }
                .padding(.horizontal, 4)
            }

            // Show the 4 visual inspection step pills while scanning; collapse once complete to maximize photo height
            if state.isScanning {
                HStack(spacing: 6) {
                    ForEach(inspectionSteps, id: \.label) { step in
                        HStack(spacing: 4) {
                            Image(systemName: step.done ? "checkmark.circle.fill" : step.icon)
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundStyle(step.done ? brandGreen : muted)
                            Text(step.label)
                                .font(.system(size: 14, weight: .semibold, design: .rounded))
                                .foregroundStyle(step.done ? ink : muted)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .frame(maxWidth: .infinity)
                        .background(step.done ? brandGreen.opacity(0.1) : Color.white.opacity(0.85), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .stroke(step.done ? brandGreen.opacity(0.25) : ink.opacity(0.07), lineWidth: 1)
                        )
                    }
                }
                .transition(.opacity.combined(with: .move(edge: .bottom)))
            }
        }
        .onAppear {
            currentPageIndex = 0
            reloadCurrentPageImage()
        }
        .onChange(of: state.pageImages) { _, _ in
            currentPageIndex = min(currentPageIndex, max(0, pagesData.count - 1))
            reloadCurrentPageImage()
        }
        .onChange(of: state.imageData) { _, _ in
            reloadCurrentPageImage()
        }
        .onChange(of: currentPageIndex) { _, _ in
            reloadCurrentPageImage()
        }
        .onChange(of: highlightedPinId) { _, newPin in
            guard pagesData.count > 1, let newPin else { return }
            let targetPage: Int?
            if state.mode == .gradeDictation, newPin.hasPrefix("word-") {
                let targetText = String(newPin.dropFirst("word-".count))
                targetPage = state.gradedWords.first(where: { $0.text == targetText })?.pageIndex
            } else if state.mode == .gradeRecitation, newPin.hasPrefix("rec-") {
                let targetId = String(newPin.dropFirst("rec-".count))
                targetPage = state.gradedRecitationItems.first(where: { $0.id == targetId })?.pageIndex
            } else {
                targetPage = nil
            }
            if let targetPage,
               pagesData.indices.contains(targetPage),
               targetPage != currentPageIndex {
                withAnimation(.easeInOut(duration: 0.16)) {
                    currentPageIndex = targetPage
                    zoomScale = 1.0
                    panOffset = .zero
                }
            }
        }
    }

    private func reloadCurrentPageImage() {
        guard pagesData.indices.contains(safePageIndex) else {
            cachedImage = state.imageData.flatMap(NSImage.init(data:))
            return
        }
        cachedImage = NSImage(data: pagesData[safePageIndex])
    }

    private func hudZoomButton(symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 24, height: 24)
        }
        .buttonStyle(.plain)
        .xiaoyaPointerHover()
    }

    private func adjustZoom(by delta: CGFloat) {
        withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
            zoomScale = max(0.6, min(4.0, zoomScale + delta))
            if zoomScale <= 1.02 {
                panOffset = .zero
            }
        }
    }

    private func aspectFitRect(imageSize: CGSize, in container: CGSize) -> CGRect {
        guard imageSize.width > 0, imageSize.height > 0, container.width > 0, container.height > 0 else {
            return CGRect(origin: .zero, size: container)
        }
        let scale = min(container.width / imageSize.width, container.height / imageSize.height)
        let w = imageSize.width * scale
        let h = imageSize.height * scale
        return CGRect(x: (container.width - w) / 2, y: (container.height - h) / 2, width: w, height: h)
    }
}
