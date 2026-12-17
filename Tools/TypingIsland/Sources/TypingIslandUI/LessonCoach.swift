import SwiftUI
import XiaoyaUI

struct LessonCoach: View {
    let session: IslandSession
    let unit: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let round = session.round
        HStack(spacing: unit * 0.32) {
            if let prompt = round.current, let key = round.target {
                VStack(spacing: 4) {
                    if !prompt.hint.isEmpty {
                        Text(prompt.hint)
                            .font(XiaoyaType.rounded(unit * 0.31, weight: .bold))
                            .foregroundStyle(Color.lagoon)
                    } else if round.streak >= 3 {
                        Text("连对 \(round.streak) 个")
                            .font(XiaoyaType.rounded(unit * 0.29, weight: .bold))
                            .foregroundStyle(Color.lagoon)
                    }
                    Text(session.wrong == nil ? "按下 \(String.keyName(key)) 键" : "找找 \(String.keyName(key)) 键")
                        .font(XiaoyaType.rounded(unit * 0.43, weight: .heavy))
                }
                .frame(width: unit * 3.4)
                HStack(spacing: unit * 0.11) {
                    let side = min(unit * 1.07, unit * 6.25 / CGFloat(prompt.keys.count))
                    ForEach(prompt.keys.indices, id: \.self) { index in
                        PromptTile(key: prompt.keys[index], side: side,
                                   current: index == round.position, done: index < round.position)
                    }
                }
                .frame(width: unit * 7.05)
                if session.showHint {
                    let finger = KeyboardLayout.finger(for: key)
                    HStack(spacing: unit * 0.18) {
                        FingerGuide(finger: finger)
                            .frame(width: unit * 2.7, height: unit * 1.26)
                            .accessibilityHidden(true)
                        Text(finger.title)
                            .font(XiaoyaType.rounded(unit * 0.305, weight: .heavy))
                    }
                    .frame(width: unit * 4.5)
                } else {
                    Label("自己找一找", systemImage: "scope")
                        .font(XiaoyaType.rounded(unit * 0.32, weight: .heavy))
                        .frame(width: unit * 4.5)
                }
            } else {
                Text("太棒了，挑战成功！")
                    .font(XiaoyaType.rounded(unit * 0.42, weight: .heavy))
            }
        }
        .frame(width: unit * 16.45, height: unit * 1.68)
        .background {
            let shell = RoundedRectangle(cornerRadius: unit * 0.48, style: .continuous)
            shell.fill(Color.island(0xA0D9E8)).offset(y: 5)
            shell.fill(.white.opacity(0.98))
        }
        .shadow(color: Color.deepSea.opacity(0.15), radius: 7, y: 4)
    }
}

private struct PromptTile: View {
    let key: Character
    let side: CGFloat
    let current: Bool
    let done: Bool

    private var top: Color {
        if current { return .island(0xFFEA71) }
        return done ? .island(0xB9F6DA) : .island(0xEFF9FC)
    }
    private var bottom: Color {
        if current { return .island(0xFFBC25) }
        return done ? .island(0x97EAC8) : .island(0xDDEEF7)
    }
    private var rim: Color {
        if current { return .island(0xE99016) }
        return done ? .island(0x4EC097) : .island(0xBDDAE7)
    }

    var body: some View {
        let tile = RoundedRectangle(cornerRadius: side * 0.24, style: .continuous)
        ZStack {
            tile.fill(rim).offset(y: side * 0.08)
            tile.fill(LinearGradient(colors: [top, bottom], startPoint: .top, endPoint: .bottom))
                .overlay(tile.strokeBorder(rim.opacity(0.62), lineWidth: 1.5))
            if key == " " {
                Image(systemName: "space")
                    .font(.system(size: side * 0.44, weight: .heavy))
                    .accessibilityLabel("空格")
            } else {
                Text(String(key))
                    .font(XiaoyaType.rounded(side * 0.65, weight: .heavy))
            }
        }
        .foregroundStyle(current ? Color.island(0x743B03) : (done ? Color.island(0x0D7059) : .island(0x557A94)))
        .frame(width: side, height: side)
        .overlay(alignment: .topTrailing) {
            if done {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: max(14, side * 0.3), weight: .bold))
                    .foregroundStyle(.white, Color.island(0x0B9A73))
                    .offset(x: 3, y: -4)
            }
        }
        .offset(y: current ? -side * 0.07 : 0)
    }
}
