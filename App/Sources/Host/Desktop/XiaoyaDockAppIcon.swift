import SwiftUI
import XiaoyaUI

// MARK: - Bespoke Dock Icons (3 Core Subjects: 语 / 数 / 英 + Shared Learning Tools)

enum XiaoyaDockIconKind: Equatable {
    case subjectChinese
    case subjectMath
    case subjectEnglish
    case toolLearningResources
    case toolGradingDesk
}

struct XiaoyaDockAppIcon: View {
    let kind: XiaoyaDockIconKind
    var size: CGFloat = 38

    private var cornerRadius: CGFloat {
        size * 0.275
    }

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(backgroundGradient)

            watermarkLayer
                .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))

            // Subtle top specular highlight for tactile macOS glass craft
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(0.24),
                            Color.white.opacity(0.04),
                            Color.clear,
                        ],
                        startPoint: .top,
                        endPoint: .center
                    )
                )

            foregroundGlyph

            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(0.38),
                            Color.white.opacity(0.10),
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.9
                )
        }
        .frame(width: size, height: size)
        .shadow(color: shadowColor.opacity(0.28), radius: 3, y: 1.5)
    }

    private var backgroundGradient: LinearGradient {
        switch kind {
        case .subjectChinese:
            // 朱砂暖橙红（语文）
            return LinearGradient(
                colors: [
                    Color(red: 0.93, green: 0.43, blue: 0.22),
                    Color(red: 0.75, green: 0.24, blue: 0.11),
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .subjectMath:
            // 沉稳钴蓝（数学）
            return LinearGradient(
                colors: [
                    Color(red: 0.26, green: 0.47, blue: 0.96),
                    Color(red: 0.13, green: 0.28, blue: 0.72),
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .subjectEnglish:
            // 清透松石绿（英语）
            return LinearGradient(
                colors: [
                    Color(red: 0.10, green: 0.68, blue: 0.58),
                    Color(red: 0.04, green: 0.46, blue: 0.41),
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .toolLearningResources:
            // 暖琥珀书卷金（学习资料 · 伴读）
            return LinearGradient(
                colors: [
                    Color(red: 0.89, green: 0.64, blue: 0.17),
                    Color(red: 0.70, green: 0.45, blue: 0.07),
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .toolGradingDesk:
            // 沉稳石板蓝灰（作业批改台）
            return LinearGradient(
                colors: [
                    Color(red: 0.31, green: 0.37, blue: 0.45),
                    Color(red: 0.17, green: 0.21, blue: 0.27),
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
    }

    private var shadowColor: Color {
        switch kind {
        case .subjectChinese: return Color(red: 0.60, green: 0.16, blue: 0.06)
        case .subjectMath: return Color(red: 0.10, green: 0.22, blue: 0.62)
        case .subjectEnglish: return Color(red: 0.03, green: 0.35, blue: 0.30)
        case .toolLearningResources: return Color(red: 0.52, green: 0.32, blue: 0.04)
        case .toolGradingDesk: return Color(red: 0.10, green: 0.13, blue: 0.18)
        }
    }

    @ViewBuilder
    private var watermarkLayer: some View {
        switch kind {
        case .subjectChinese:
            // Subtle traditional 米字格 hairline guides
            Canvas { ctx, sz in
                let inset: CGFloat = 5
                let rect = CGRect(x: inset, y: inset, width: sz.width - inset * 2, height: sz.height - inset * 2)
                var path = Path()
                path.addRoundedRect(in: rect, cornerSize: CGSize(width: 4, height: 4))
                path.move(to: CGPoint(x: rect.midX, y: rect.minY))
                path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
                path.move(to: CGPoint(x: rect.minX, y: rect.midY))
                path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
                ctx.stroke(path, with: .color(Color.white.opacity(0.14)), style: StrokeStyle(lineWidth: 0.75, dash: [2, 2]))
            }
        case .subjectMath:
            // Subtle geometric coordinate grid lines
            Canvas { ctx, sz in
                let step: CGFloat = sz.width / 4
                var path = Path()
                for i in 1...3 {
                    let pos = step * CGFloat(i)
                    path.move(to: CGPoint(x: pos, y: 4))
                    path.addLine(to: CGPoint(x: pos, y: sz.height - 4))
                    path.move(to: CGPoint(x: 4, y: pos))
                    path.addLine(to: CGPoint(x: sz.width - 4, y: pos))
                }
                ctx.stroke(path, with: .color(Color.white.opacity(0.11)), lineWidth: 0.7)
            }
        case .subjectEnglish:
            // Subtle radiating acoustic arcs at bottom-right
            Canvas { ctx, sz in
                let center = CGPoint(x: sz.width - 2, y: sz.height - 2)
                for radius in [14.0, 21.0, 28.0] {
                    var arc = Path()
                    arc.addArc(center: center, radius: radius, startAngle: .degrees(180), endAngle: .degrees(270), clockwise: false)
                    ctx.stroke(arc, with: .color(Color.white.opacity(0.13)), lineWidth: 1.0)
                }
            }
        case .toolLearningResources, .toolGradingDesk:
            EmptyView()
        }
    }

    @ViewBuilder
    private var foregroundGlyph: some View {
        switch kind {
        case .subjectChinese:
            subjectCharacter("语")
        case .subjectMath:
            subjectCharacter("数")
        case .subjectEnglish:
            subjectCharacter("英")
        case .toolLearningResources:
            Image(systemName: "book.pages.fill")
                .font(XiaoyaType.rounded(max(13, size * 0.48), weight: .semibold))
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.18), radius: 1.5, y: 1)
        case .toolGradingDesk:
            ZStack(alignment: .bottomTrailing) {
                Image(systemName: "doc.text.viewfinder")
                    .font(XiaoyaType.rounded(max(13, size * 0.49), weight: .semibold))
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.20), radius: 1.5, y: 1)

                Image(systemName: "checkmark.circle.fill")
                    .font(XiaoyaType.rounded(max(13, size * 0.35), weight: .bold))
                    .foregroundStyle(Color(red: 0.34, green: 0.88, blue: 0.64))
                    .background(
                        Circle()
                            .fill(Color(red: 0.17, green: 0.21, blue: 0.27))
                            .frame(width: size * 0.30, height: size * 0.30)
                    )
                    .offset(x: 5, y: 5)
            }
        }
    }

    private func subjectCharacter(_ char: String) -> some View {
        Text(char)
            .font(XiaoyaType.rounded(max(13, size * 0.56), weight: .heavy))
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.22), radius: 1.6, y: 1)
    }
}

struct XiaoyaDockSectionDivider: View {
    var body: some View {
        Capsule()
            .fill(Color.primary.opacity(0.16))
            .frame(width: 1.2, height: 28)
            .overlay(
                Capsule()
                    .fill(Color.white.opacity(0.32))
                    .frame(width: 0.6, height: 28)
                    .offset(x: 0.7)
            )
            .padding(.horizontal, 2)
            .padding(.bottom, 8)
            .accessibilityHidden(true)
    }
}
