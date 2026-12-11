import AppKit
import SwiftUI
import XiaoyaCore
import XiaoyaPlatform

/// Normalized bounding box overlay item rendered on top of the scanned photo.
struct ChinesePhotoCalloutPin: Identifiable, Equatable {
    enum Kind: Equatable {
        case goodChar
        case fixChar
        case wrongWord
    }

    let id: String
    let label: String
    let kind: Kind
    let rect: CGRect // normalized 0...1 (x, y, width, height)

    static func normalizedRect(from bbox: [Double]?) -> CGRect? {
        guard let b = bbox, b.count == 4 else { return nil }
        let x = max(0, min(1, b[0]))
        let y = max(0, min(1, b[1]))
        let w = max(0, min(1 - x, b[2]))
        let h = max(0, min(1 - y, b[3]))
        guard w >= 0.01, h >= 0.01 else { return nil }
        return CGRect(x: x, y: y, width: w, height: h)
    }
}

/// Left-hand visual stage: scanned photo + animated laser sweep + live visual inspection steps
/// + interactive bounding-box highlights for good chars, fix char, or flagged dictation words.
struct ChinesePhotoScanStageView: View {
    let state: ChineseAIGradingVisualState
    let brandGreen: Color
    let ink: Color
    let muted: Color
    @Binding var highlightedPinId: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var calloutPins: [ChinesePhotoCalloutPin] {
        var pins: [ChinesePhotoCalloutPin] = []
        switch state.mode {
        case .scoreHandwriting:
            for (idx, best) in state.bestChars.enumerated() {
                if let rect = ChinesePhotoCalloutPin.normalizedRect(from: best.bbox), !best.char.isEmpty {
                    pins.append(.init(id: "best-\(idx)-\(best.char)", label: best.char, kind: .goodChar, rect: rect))
                }
            }
            if let fix = state.fixChar, !fix.char.isEmpty,
               let rect = ChinesePhotoCalloutPin.normalizedRect(from: fix.bbox) {
                pins.append(.init(id: "fix-\(fix.char)", label: "改·\(fix.char)", kind: .fixChar, rect: rect))
            }
        case .gradeDictation:
            for item in state.gradedWords where item.isWrong {
                if let rect = ChinesePhotoCalloutPin.normalizedRect(from: item.bbox) {
                    pins.append(.init(id: "word-\(item.text)", label: item.text, kind: .wrongWord, rect: rect))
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
                ("逐词核对", "text.badge.checkmark", !state.gradedWords.isEmpty || state.isComplete),
                ("错因定位", "exclamationmark.bubble", state.isComplete),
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
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color(red: 0.08, green: 0.11, blue: 0.10))

                if let data = state.imageData, let nsImage = NSImage(data: data) {
                    GeometryReader { geo in
                        let fitted = aspectFitRect(imageSize: nsImage.size, in: geo.size)
                        ZStack(alignment: .topLeading) {
                            Image(nsImage: nsImage)
                                .resizable()
                                .aspectRatio(contentMode: .fit)
                                .frame(width: geo.size.width, height: geo.size.height)

                            // Normalized bounding-box highlights mapped onto the fitted image rect
                            ForEach(calloutPins) { pin in
                                let box = CGRect(
                                    x: fitted.minX + pin.rect.minX * fitted.width,
                                    y: fitted.minY + pin.rect.minY * fitted.height,
                                    width: max(22, pin.rect.width * fitted.width),
                                    height: max(22, pin.rect.height * fitted.height)
                                )
                                let color: Color = pin.kind == .goodChar ? brandGreen : (pin.kind == .fixChar ? Color.orange : Color.red)
                                let isFocused = highlightedPinId == pin.id
                                ZStack(alignment: .topLeading) {
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .fill(color.opacity(isFocused ? 0.24 : 0.12))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                                .stroke(color, style: StrokeStyle(lineWidth: isFocused ? 2.4 : 1.6, dash: pin.kind == .fixChar ? [5, 3] : []))
                                        )
                                        .frame(width: box.width, height: box.height)
                                    Text(pin.label)
                                        .font(.system(size: 10, weight: .bold, design: .rounded))
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 1.5)
                                        .background(color, in: Capsule())
                                        .offset(y: -16)
                                }
                                .position(x: box.midX, y: box.midY)
                                .onTapGesture {
                                    highlightedPinId = (highlightedPinId == pin.id) ? nil : pin.id
                                }
                                .transition(.scale.combined(with: .opacity))
                            }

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
                                        .frame(height: 56)
                                        .position(x: geo.size.width / 2, y: beamY)

                                        Rectangle()
                                            .fill(brandGreen.opacity(0.95))
                                            .frame(width: geo.size.width, height: 2)
                                            .shadow(color: brandGreen.opacity(0.85), radius: 6, y: 0)
                                            .position(x: geo.size.width / 2, y: beamY)
                                    }
                                }
                            }

                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(
                                    state.isScanning ? brandGreen.opacity(0.6) : (state.isComplete ? brandGreen.opacity(0.35) : Color.white.opacity(0.18)),
                                    style: StrokeStyle(lineWidth: 1.4, dash: state.isScanning ? [7, 5] : [])
                                )
                                .padding(8)
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                } else {
                    VStack(spacing: 8) {
                        Image(systemName: "doc.viewfinder")
                            .font(.system(size: 32))
                            .foregroundStyle(.white.opacity(0.55))
                        Text("照片预览")
                            .font(.system(size: 12))
                            .foregroundStyle(.white.opacity(0.65))
                    }
                }

                // Bottom scan status pill
                VStack {
                    Spacer()
                    HStack(spacing: 6) {
                        if state.isScanning {
                            ProgressView().controlSize(.small).tint(.white)
                        } else {
                            Image(systemName: state.errorMessage == nil ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(.white)
                        }
                        Text(state.isScanning ? "扫描分析中…" : (calloutPins.isEmpty ? "扫描完成" : "已标注 \(calloutPins.count) 处重点"))
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white)
                    }
                    .padding(.horizontal, 11)
                    .padding(.vertical, 5)
                    .background(Color.black.opacity(0.64), in: Capsule())
                    .padding(.bottom, 10)
                }
            }
            .frame(maxHeight: .infinity)

            // Compact visual inspection step pills
            HStack(spacing: 6) {
                ForEach(inspectionSteps, id: \.label) { step in
                    HStack(spacing: 4) {
                        Image(systemName: step.done ? "checkmark.circle.fill" : step.icon)
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(step.done ? brandGreen : muted)
                        Text(step.label)
                            .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                            .foregroundStyle(step.done ? ink : muted)
                    }
                    .padding(.horizontal, 7)
                    .padding(.vertical, 4)
                    .frame(maxWidth: .infinity)
                    .background(step.done ? brandGreen.opacity(0.1) : Color.white.opacity(0.72), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .stroke(step.done ? brandGreen.opacity(0.24) : ink.opacity(0.06), lineWidth: 1)
                    )
                }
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
