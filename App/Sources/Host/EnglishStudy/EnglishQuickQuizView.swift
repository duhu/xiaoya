import SwiftUI
import XiaoyaCore
import XiaoyaPlatform
import XiaoyaUI

struct EnglishQuickQuizView: View {
    @ObservedObject var controller: EnglishStudyController
    let accent: Color

    var body: some View {
        VStack(spacing: 18) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(controller.quickSessionTitle.isEmpty ? "快速复习" : controller.quickSessionTitle)
                        .font(XiaoyaType.rounded(XiaoyaType.pageTitle, weight: .bold))
                        .foregroundStyle(XiaoyaPalette.ink)
                    Text("仅作认读预热与碎片巩固，不改写纸上默写「已会」状态")
                        .font(XiaoyaType.rounded(XiaoyaType.caption))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                }
                Spacer()
                HStack(spacing: 4) {
                    ForEach(EnglishQuickQuizMode.allCases, id: \.self) { mode in
                        let active = controller.quickMode == mode
                        Button {
                            Task { await controller.startQuickQuiz(mode: mode) }
                        } label: {
                            Text(mode.title)
                                .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: active ? .semibold : .medium))
                                .padding(.horizontal, 14)
                                .padding(.vertical, 7)
                                .foregroundStyle(active ? XiaoyaAccentContrast(accent).onPaper : XiaoyaPalette.secondaryInk)
                                .background(active ? XiaoyaPalette.cardSurface : .clear, in: Capsule())
                        }
                        .buttonStyle(PlainQuizButtonStyle())
                    }
                }
                .padding(4)
                .background(XiaoyaPalette.subtleSurface, in: Capsule())
            }

            if controller.isLoadingQuiz {
                Text("正在出题…")
                    .font(XiaoyaType.rounded(XiaoyaType.body))
                    .foregroundStyle(XiaoyaPalette.secondaryInk)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 60)
                    .xiaoyaPaperCard(cornerRadius: 18, padding: 24)
            } else if controller.quickDone || controller.quickQuestions.isEmpty {
                VStack(spacing: 14) {
                    Text("\(controller.quickScore) / \(max(1, controller.quickQuestions.count))")
                        .font(XiaoyaType.rounded(46, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(XiaoyaAccentContrast(accent).onPaper)
                    Text(controller.quickQuestions.isEmpty ? "暂无可练习单词，请先在后台导入" : "本轮快速复习已完成")
                        .font(XiaoyaType.rounded(XiaoyaType.body))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                    Button("再来一轮") {
                        Task { await controller.startQuickQuiz() }
                    }
                    .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent))
                }
                .frame(maxWidth: 600)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 48)
                .xiaoyaPaperCard(cornerRadius: 20, padding: 24)
            } else {
                let q = controller.quickQuestions[controller.quickIndex]
                let pct = Double(controller.quickIndex + (controller.quickSelectedOptionId == nil ? 0 : 1)) / Double(controller.quickQuestions.count)

                VStack(spacing: 20) {
                    HStack {
                        Text("第 \(controller.quickIndex + 1) / \(controller.quickQuestions.count) 题")
                            .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(XiaoyaPalette.secondaryInk)
                        Spacer()
                        Text(controller.quickMode.subtitle)
                            .font(XiaoyaType.rounded(XiaoyaType.caption))
                            .foregroundStyle(XiaoyaPalette.tertiaryInk)
                    }

                    XiaoyaProgressTrack(value: pct, total: 1, accent: accent)

                    VStack(spacing: 10) {
                        if controller.quickMode == .enToZh {
                            Text(q.word)
                                .font(XiaoyaType.rounded(36, weight: .bold))
                                .foregroundStyle(XiaoyaPalette.ink)
                            HStack(spacing: 10) {
                                if !q.phoneticUs.isEmpty {
                                    Text(q.phoneticUs)
                                        .font(XiaoyaType.mono(XiaoyaType.subhead, weight: .regular))
                                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                                }
                                Button {
                                    controller.speakWord(q.word)
                                } label: {
                                    Label("发音", systemImage: "speaker.wave.2")
                                }
                                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                            }
                        } else {
                            Text(q.zhSummary)
                                .font(XiaoyaType.rounded(30, weight: .bold))
                                .foregroundStyle(XiaoyaPalette.ink)
                            Button {
                                controller.speakWord(q.word)
                            } label: {
                                Label("播放美音", systemImage: "speaker.wave.2")
                            }
                            .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                        }
                    }
                    .padding(.vertical, 8)

                    VStack(spacing: 10) {
                        ForEach(q.options) { opt in
                            let selected = controller.quickSelectedOptionId == opt.wordId
                            let isRight = opt.wordId == q.wordId
                            let answered = controller.quickSelectedOptionId != nil
                            let bg: Color = !answered
                                ? XiaoyaPalette.warmPaper
                                : (isRight ? accent.opacity(0.14) : (selected ? XiaoyaPalette.statusCoral.opacity(0.12) : XiaoyaPalette.warmPaper))
                            let fg: Color = !answered
                                ? XiaoyaPalette.ink
                                : (isRight ? XiaoyaAccentContrast(accent).onPaper : (selected ? XiaoyaPalette.statusCoral : XiaoyaPalette.tertiaryInk))
                            let border: Color = !answered
                                ? XiaoyaPalette.strongHairline
                                : (isRight ? accent : (selected ? XiaoyaPalette.statusCoral : XiaoyaPalette.hairline))

                            Button {
                                controller.selectQuickOption(opt.wordId)
                            } label: {
                                HStack {
                                    Text(controller.quickMode == .enToZh ? "\(opt.pos)\(opt.pos.isEmpty ? "" : " ")\(opt.zh)" : opt.word)
                                        .font(XiaoyaType.rounded(XiaoyaType.body, weight: .semibold))
                                        .foregroundStyle(fg)
                                    Spacer()
                                    if answered && isRight {
                                        Image(systemName: "checkmark")
                                            .foregroundStyle(XiaoyaAccentContrast(accent).onPaper)
                                    } else if answered && selected {
                                        Image(systemName: "xmark")
                                            .foregroundStyle(XiaoyaPalette.statusCoral)
                                    }
                                }
                                .padding(.horizontal, 18)
                                .padding(.vertical, 14)
                                .background(bg, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                                        .strokeBorder(border, lineWidth: 1)
                                )
                            }
                            .buttonStyle(PlainQuizButtonStyle())
                            .disabled(answered)
                        }
                    }

                    if controller.quickSelectedOptionId != nil {
                        HStack {
                            Text(controller.quickSelectedOptionId == q.wordId ? "回答正确" : "正确答案：\(controller.quickMode == .enToZh ? q.zhSummary : q.word)")
                                .font(XiaoyaType.rounded(XiaoyaType.subhead))
                                .foregroundStyle(XiaoyaPalette.secondaryInk)
                            Spacer()
                            Button(controller.quickIndex < controller.quickQuestions.count - 1 ? "下一题" : "查看结果") {
                                Task { await controller.advanceQuickQuiz() }
                            }
                            .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent, compact: true))
                        }
                        .padding(.top, 4)
                    }
                }
                .frame(maxWidth: 660)
                .frame(maxWidth: .infinity)
                .xiaoyaPaperCard(cornerRadius: 20, padding: 26)
            }
        }
    }
}

private struct PlainQuizButtonStyle: ButtonStyle {
    @State private var hovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.985 : (hovered ? 1.005 : 1.0))
            .animation(.easeOut(duration: 0.14), value: hovered)
            .xiaoyaPointerHover { hovered = $0 }
    }
}
