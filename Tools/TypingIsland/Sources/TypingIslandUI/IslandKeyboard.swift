import SwiftUI
import XiaoyaUI

/// ANSI 60% 主键区。用标准 15u 宽度保持各行交错位置，手指回位时能摸到 F、J 定位线。
struct IslandKeyboard: View {
    let target: Character?
    let depressed: Character?
    let wrong: Character?
    let unit: CGFloat

    struct Cap {
        let label: String
        let width: CGFloat
        let key: Character?

        init(_ label: String, _ width: CGFloat = 1) {
            self.label = label
            self.width = width
            key = label == "空格" ? " " : (label.count == 1 ? label.first : nil)
        }

        static func row(_ string: String) -> [Cap] { string.map { Cap(String($0)) } }
    }

    static let rows: [[Cap]] = [
        Cap.row("\u{60}1234567890-=") + [Cap("delete", 2)],
        [Cap("tab", 1.5)] + Cap.row("QWERTYUIOP[]") + [Cap("\\", 1.5)],
        [Cap("caps lock", 1.75)] + Cap.row("ASDFGHJKL;'") + [Cap("return", 2.25)],
        [Cap("shift", 2.25)] + Cap.row("ZXCVBNM,./") + [Cap("shift", 2.75)],
        [Cap("fn"), Cap("⌃"), Cap("⌥"), Cap("⌘", 1.25),
         Cap("空格", 5.5), Cap("⌘", 1.25), Cap("⌥"), Cap("←"), Cap("↑↓"), Cap("→")]
    ]

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Self.rows.indices, id: \.self) { index in
                let row = Self.rows[index]
                HStack(spacing: 0) {
                    ForEach(row.indices, id: \.self) { i in
                        let cap = row[i]
                        Keycap(
                            cap: cap, unit: unit,
                            lit: cap.key != nil && target == cap.key,
                            pushed: cap.key != nil && depressed == cap.key,
                            missed: cap.key != nil && wrong == cap.key
                        )
                        .frame(width: cap.width * unit, height: unit * 0.95)
                    }
                }
            }
        }
        .padding(unit * 0.075)
        .background {
            RoundedRectangle(cornerRadius: unit * 0.24, style: .continuous)
                .fill(Color.island(0x277D94).gradient.shadow(.inner(color: .black.opacity(0.25), radius: 4, y: 3)))
                .overlay(RoundedRectangle(cornerRadius: unit * 0.24).stroke(.white.opacity(0.6), lineWidth: 2))
        }
        .padding(unit * 0.21)
        .background {
            let shell = RoundedRectangle(cornerRadius: unit * 0.47, style: .continuous)
            ZStack {
                shell.fill(LinearGradient(colors: [.island(0x2EACC0), .island(0x137C99)], startPoint: .leading, endPoint: .trailing))
                    .offset(y: unit * 0.16)
                    .shadow(color: .island(0x074666).opacity(0.36), radius: unit * 0.22, y: unit * 0.22)
                shell.fill(LinearGradient(colors: [.island(0xB0FAF6), .island(0x66DBE0), .island(0x45CADB)],
                                           startPoint: .topLeading, endPoint: .bottomTrailing))
                    .overlay(shell.strokeBorder(LinearGradient(colors: [.white, .white.opacity(0.33)],
                                                               startPoint: .top, endPoint: .bottom), lineWidth: 2.5))
            }
        }
        .padding(.bottom, unit * 0.16)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(target.map { "请在实体键盘上按一下 \(String.keyName($0))" } ?? "实体键盘练习")
    }
}

private struct Keycap: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let cap: IslandKeyboard.Cap
    let unit: CGFloat
    let lit: Bool
    let pushed: Bool
    let missed: Bool

    private var special: Bool { cap.key == nil || cap.key == " " }
    private var home: Bool { cap.key == "F" || cap.key == "J" }
    private var ink: Color {
        if missed { return .island(0x912D37) }
        if lit { return .island(0x793700) }
        return special ? .island(0x216379) : .island(0x214B65)
    }

    // 上沿、键面、侧壁、下沿。受光面稍窄，按下时压低键面，底部保持在原位。
    private var colors: (Color, Color, Color, Color) {
        if missed { return (.island(0xFFE5D9), .island(0xFF9E88), .island(0xED7966), .island(0xC95250)) }
        if lit { return (.island(0xFFF49B), .island(0xFFBB27), .island(0xFEA02F), .island(0xE47B0C)) }
        if pushed { return (.island(0xC7FFCC), .island(0x72EDAC), .island(0x4AC593), .island(0x2F9F88)) }
        if special { return (.island(0xE6FBFF), .island(0xAEE9F3), .island(0x87CDDC), .island(0x5DA2B9)) }
        return (.white, .island(0xFFF9EF), .island(0xE9E2D7), .island(0xB9B9B7))
    }

    private var fontSize: CGFloat {
        if cap.label == "空格" { return max(16, unit * 0.28) }
        if let key = cap.key { return unit * (KeyboardLayout.supports(key) ? 0.42 : 0.32) }
        return max(XiaoyaType.floor, unit * (cap.label.count >= 6 ? 0.218 : 0.254))
    }

    var body: some View {
        let face = RoundedRectangle(cornerRadius: unit * 0.168, style: .continuous)
        let shade = colors
        let depth = unit * (pushed ? 0.035 : 0.136)
        ZStack {
            face.fill(LinearGradient(colors: [shade.2, shade.3], startPoint: .center, endPoint: .bottom))
                .shadow(color: .island(0x0F4864).opacity(0.48), radius: 1.6, y: 2)
            face.fill(LinearGradient(colors: [shade.0, shade.1], startPoint: .top, endPoint: .bottom))
                .overlay(face.strokeBorder(.white.opacity(0.85), lineWidth: unit * 0.027))
                .overlay {
                    Text(cap.label)
                        .font(XiaoyaType.rounded(fontSize, weight: special ? .bold : .heavy))
                        .lineLimit(1)
                        .foregroundStyle(ink)
                        .shadow(color: .white.opacity(0.7), radius: 0.3, y: 1)
                        .offset(y: home ? -unit * 0.032 : 0)
                }
                .overlay(alignment: .bottom) {
                    if home {
                        Capsule().fill(ink.opacity(0.68))
                            .frame(width: unit * 0.29, height: max(3, unit * 0.052))
                            .shadow(color: .white, radius: 0.5, y: 1)
                            .padding(.bottom, unit * 0.065)
                    }
                }
                .padding(.horizontal, unit * 0.035)
                .padding(.bottom, depth)
            if lit {
                face.stroke(Color.island(0xFFAC12), lineWidth: 3)
                    .shadow(color: .yellow, radius: 5)
            }
        }
        .padding(unit * 0.037)
        .padding(.top, unit * 0.135 - depth)
        .offset(y: lit && !pushed && !reduceMotion ? -unit * 0.055 : 0)
        .animation(XiaoyaMotion.resolve(XiaoyaMotion.press, reduceMotion: reduceMotion), value: pushed)
        .animation(XiaoyaMotion.resolve(XiaoyaMotion.micro, reduceMotion: reduceMotion), value: lit)
    }
}
