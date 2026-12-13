import SwiftUI

/// 从孩子低头看键盘的角度展示两只手，拇指在内侧。
struct FingerGuide: View {
    let finger: Finger

    var body: some View {
        GeometryReader { proxy in
            let scale = min(proxy.size.width / 215, proxy.size.height / 100)
            HStack(spacing: 15) {
                hand([.leftPinky, .leftRing, .leftMiddle, .leftIndex, .leftThumb])
                hand([.rightPinky, .rightRing, .rightMiddle, .rightIndex, .rightThumb])
                    .scaleEffect(x: -1, y: 1)
            }
            .scaleEffect(scale)
            .position(x: proxy.size.width / 2, y: proxy.size.height / 2)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(finger.title)
    }

    private func hand(_ fingers: [Finger]) -> some View {
        ZStack(alignment: .topLeading) {
            Self.silhouette
                .fill(LinearGradient(
                    colors: [Color(red: 1, green: 0.91, blue: 0.77), Color(red: 1, green: 0.73, blue: 0.54)],
                    startPoint: .topLeading, endPoint: .bottomTrailing
                )
                .shadow(.inner(color: .white.opacity(0.85), radius: 2, x: 1.4, y: 2))
                .shadow(.inner(color: Color(red: 0.73, green: 0.32, blue: 0.16).opacity(0.45), radius: 3.5, x: -2, y: -3.5)))
                .stroke(Color(red: 0.82, green: 0.43, blue: 0.27).opacity(0.55), style: StrokeStyle(lineWidth: 1.2, lineJoin: .round))
                .shadow(color: .brown.opacity(0.23), radius: 2, y: 2.5)

            Circle()
                .fill(RadialGradient(colors: [.white.opacity(0.35), .clear], center: .center, startRadius: 1, endRadius: 29))
                .frame(width: 58, height: 58)
                .position(x: 39, y: 56)

            ForEach(fingers.indices, id: \.self) { index in
                let tip = Self.tips[index]
                if finger == fingers[index] {
                    Self.digits[index]
                        .fill(LinearGradient(
                            colors: [Color(red: 1, green: 0.81, blue: 0.20), Color(red: 1, green: 0.58, blue: 0.07)],
                            startPoint: .topLeading, endPoint: .bottomTrailing
                        )
                        .shadow(.inner(color: .white.opacity(0.8), radius: 1, x: 1, y: 2))
                        .shadow(.inner(color: .orange, radius: 2, x: -1.5, y: -2)))
                        .stroke(Color(red: 0.90, green: 0.39, blue: 0.02), lineWidth: 1.6)
                        .shadow(color: .orange.opacity(0.45), radius: 3, y: 1)
                    Circle()
                        .fill(.white)
                        .frame(width: 8, height: 8)
                        .shadow(color: .brown.opacity(0.4), radius: 0.8, y: 1)
                        .position(tip)
                } else {
                    Ellipse()
                        .fill(.white.opacity(0.52))
                        .frame(width: 5, height: 3)
                        .rotationEffect(.degrees(-32))
                        .position(x: tip.x - 2, y: tip.y - 3.5)
                }
            }
        }
        .frame(width: 100, height: 100)
    }

    // 共用左手的 100 × 100 坐标，手指依次为小指、无名指、中指、食指、拇指。
    private static let tips = [
        CGPoint(x: 9, y: 35), CGPoint(x: 26, y: 20), CGPoint(x: 46, y: 12),
        CGPoint(x: 67, y: 18), CGPoint(x: 89, y: 50)
    ]

    private static let digits: [Path] = {
        let roots = [
            CGPoint(x: 17, y: 57), CGPoint(x: 31, y: 49), CGPoint(x: 46, y: 47),
            CGPoint(x: 62, y: 49), CGPoint(x: 72, y: 69)
        ]
        let widths: [CGFloat] = [14, 15, 16, 16, 17]
        return tips.indices.map { i in
            var path = Path()
            path.move(to: tips[i])
            path.addLine(to: roots[i])
            return path.strokedPath(StrokeStyle(lineWidth: widths[i], lineCap: .round))
        }
    }()

    private static let silhouette: Path = {
        var palm = Path()
        palm.move(to: CGPoint(x: 10, y: 58))
        palm.addCurve(to: CGPoint(x: 70, y: 48), control1: CGPoint(x: 12, y: 40), control2: CGPoint(x: 68, y: 36))
        palm.addCurve(to: CGPoint(x: 78, y: 75), control1: CGPoint(x: 72, y: 56), control2: CGPoint(x: 87, y: 64))
        palm.addCurve(to: CGPoint(x: 47, y: 94), control1: CGPoint(x: 67, y: 89), control2: CGPoint(x: 64, y: 94))
        palm.addCurve(to: CGPoint(x: 10, y: 58), control1: CGPoint(x: 20, y: 94), control2: CGPoint(x: 15, y: 79))
        let shape = digits.reduce(palm) { $0.union($1) }
        // 先扩张再收缩，使指缝在小尺寸下仍有圆润过渡。
        let edge = StrokeStyle(lineWidth: 1.5, lineJoin: .round)
        let enlarged = shape.union(shape.strokedPath(edge))
        return enlarged.subtracting(enlarged.strokedPath(edge))
    }()
}
