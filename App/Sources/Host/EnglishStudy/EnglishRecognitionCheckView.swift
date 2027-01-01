import SwiftUI
import XiaoyaCore
import XiaoyaPlatform
import XiaoyaUI

/// Zero-misjudgment two-step recognition check for Three-Skills (三会: listen/read/recognize) words:
/// Step 1: Listen to US audio and pick Chinese meaning (4-choice objective).
/// Step 2: See complete word + syllable breakdown, listen & read aloud, self-confirm ("会读认识" / "还不熟").
/// Submits `recognition_check` to advance Ebbinghaus review / 7-round wrong curves formally.
@MainActor
struct EnglishRecognitionCheckView: View {
    @ObservedObject var controller: EnglishStudyController
    let accent: Color

    private var currentWord: EnglishWordItem? {
        guard controller.recognitionIndex < controller.recognitionWords.count else { return nil }
        return controller.recognitionWords[controller.recognitionIndex]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            if controller.recognitionStep == .completed, let summary = controller.recognitionSummary {
                completedView(summary)
            } else if let word = currentWord {
                progressHeader
                if controller.recognitionStep == .listenPickMeaning {
                    listenStepCard(word)
                } else {
                    readAloudStepCard(word)
                }
            } else {
                VStack(spacing: 10) {
                    Text("当前没有待打卡的三会词")
                        .font(XiaoyaType.rounded(XiaoyaType.cardTitle, weight: .semibold))
                        .foregroundStyle(XiaoyaPalette.ink)
                    Button("返回日历") {
                        controller.screen = .calendar
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent))
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 60)
                .xiaoyaPaperCard(cornerRadius: 18, padding: 24)
            }
        }
        .frame(maxWidth: 760)
        .frame(maxWidth: .infinity)
    }

    private var progressHeader: some View {
        HStack {
            Text(controller.recognitionTitle)
                .font(XiaoyaType.rounded(XiaoyaType.sectionTitle, weight: .bold))
                .foregroundStyle(XiaoyaPalette.ink)
            Spacer()
            Text("第 \(controller.recognitionIndex + 1) / \(max(1, controller.recognitionWords.count)) 词 · 三会听读认")
                .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(XiaoyaPalette.secondaryInk)
        }
    }

    private func listenStepCard(_ word: EnglishWordItem) -> some View {
        let choices = controller.recognitionChoicesByWordId[word.id] ?? [word.zhSummary]
        return VStack(spacing: 20) {
            VStack(spacing: 8) {
                Text("第 1 步 · 听音选中文释义")
                    .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                    .foregroundStyle(XiaoyaAccentContrast(accent).onPaper)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 4)
                    .background(accent.opacity(0.12), in: Capsule())

                Text("听美音朗读，选出正确的中文意思")
                    .font(XiaoyaType.rounded(XiaoyaType.cardTitle, weight: .semibold))
                    .foregroundStyle(XiaoyaPalette.ink)
            }

            Button {
                controller.speakWord(word.word)
            } label: {
                Label("再听一遍美音", systemImage: "speaker.wave.2.fill")
            }
            .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent))

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                ForEach(choices, id: \.self) { option in
                    Button {
                        controller.pickRecognitionMeaning(option)
                    } label: {
                        Text(option)
                            .font(XiaoyaType.rounded(XiaoyaType.body, weight: .semibold))
                            .foregroundStyle(XiaoyaPalette.ink)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 16)
                            .padding(.horizontal, 14)
                            .background(XiaoyaPalette.warmPaper, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .strokeBorder(XiaoyaPalette.strongHairline, lineWidth: 1)
                            )
                    }
                    .buttonStyle(.plain)
                    .xiaoyaPointerHover()
                }
            }
        }
        .frame(maxWidth: .infinity)
        .xiaoyaPaperCard(cornerRadius: 20, padding: 28)
    }

    private func readAloudStepCard(_ word: EnglishWordItem) -> some View {
        VStack(spacing: 18) {
            HStack(spacing: 8) {
                Image(systemName: controller.recognitionListenCorrect ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .foregroundStyle(controller.recognitionListenCorrect ? accent : XiaoyaPalette.statusCoral)
                Text(controller.recognitionListenCorrect ? "听音选义正确！现在开口大声跟读一遍" : "刚才选偏了，先看完整词形并大声跟读一遍")
                    .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .semibold))
                    .foregroundStyle(controller.recognitionListenCorrect ? XiaoyaAccentContrast(accent).onPaper : XiaoyaPalette.statusCoral)
            }

            EnglishWordWithSyllablesView(
                word: word.word,
                chunks: word.displayChunks,
                accent: accent,
                wordFontSize: 38,
                syllableSize: .regular,
                alignment: .center,
                activeIndex: controller.activeSyllableIndex,
                onTapChunk: { _ in controller.speakSyllables(for: word) }
            )

            VStack(spacing: 4) {
                if !word.phoneticUs.isEmpty {
                    Text(word.phoneticUs)
                        .font(XiaoyaType.mono(XiaoyaType.body, weight: .regular))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                }
                Text("\(word.primaryPos)\(word.primaryPos.isEmpty ? "" : " ")\(word.zhSummary)")
                    .font(XiaoyaType.rounded(XiaoyaType.cardTitle, weight: .semibold))
                    .foregroundStyle(XiaoyaPalette.ink)
            }

            HStack(spacing: 10) {
                Button {
                    controller.speakWord(word.word)
                } label: {
                    Label("听示范美音", systemImage: "speaker.wave.2")
                }
                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent))

                Button {
                    controller.speakSyllables(for: word)
                } label: {
                    Label("按音节慢读", systemImage: "textformat.abc")
                }
                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent))
            }

            XiaoyaHairlineDivider()

            HStack(spacing: 14) {
                Button {
                    controller.completeRecognitionCurrentWord(canReadAloud: false)
                } label: {
                    Label("还不熟（记入错词7次巩固）", systemImage: "arrow.uturn.backward")
                }
                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: XiaoyaPalette.statusCoral))
                .disabled(controller.isSubmittingRecognition)

                Button {
                    controller.completeRecognitionCurrentWord(canReadAloud: true)
                } label: {
                    let isLast = controller.recognitionIndex == controller.recognitionWords.count - 1
                    let labelText: String = {
                        if !controller.recognitionListenCorrect {
                            return isLast ? "记入错词7次巩固 · 完成打卡" : "已跟读（记入错词）· 下一个"
                        }
                        return isLast ? "会读认识 · 完成打卡" : "会读认识 · 下一个"
                    }()
                    Label(labelText, systemImage: controller.recognitionListenCorrect ? "checkmark" : "arrow.right")
                }
                .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent))
                .disabled(controller.isSubmittingRecognition)
            }
        }
        .frame(maxWidth: .infinity)
        .xiaoyaPaperCard(cornerRadius: 20, padding: 28)
    }

    private func completedView(_ summary: EnglishRecognitionSummary) -> some View {
        VStack(spacing: 18) {
            Text("三会词听读认打卡完成")
                .font(XiaoyaType.rounded(XiaoyaType.pageTitle, weight: .bold))
                .foregroundStyle(XiaoyaPalette.ink)

            Text("共 \(summary.total) 词 · 通过 \(summary.correct) 词 · 需巩固 \(summary.wrong) 词\(summary.newlyMastered > 0 ? " · 新掌握 \(summary.newlyMastered) 词" : "")")
                .font(XiaoyaType.rounded(XiaoyaType.body, weight: .medium))
                .foregroundStyle(XiaoyaPalette.secondaryInk)

            if let reward = summary.reward, reward.hasVisibleReward {
                EnglishRewardStripView(reward: reward, accent: accent)
            }

            if !summary.wrongWords.isEmpty {
                XiaoyaHairlineDivider()
                VStack(alignment: .leading, spacing: 8) {
                    Text("已进入错词 7 次巩固曲线（\(summary.wrongWords.count) 词）")
                        .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .semibold))
                        .foregroundStyle(XiaoyaPalette.statusCoral)
                    ForEach(summary.wrongWords) { w in
                        HStack {
                            EnglishWordWithSyllablesView(
                                word: w.word,
                                chunks: w.displayChunks,
                                accent: accent,
                                wordFontSize: XiaoyaType.body,
                                syllableSize: .mini
                            )
                            Spacer()
                            Text(w.zhSummary)
                                .font(XiaoyaType.rounded(XiaoyaType.subhead))
                                .foregroundStyle(XiaoyaPalette.secondaryInk)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            HStack(spacing: 12) {
                if controller.activeStudyActivity != nil {
                    if let nextActivity = controller.nextTodayStudyActivityAfterCurrent {
                        Button("返回今日学习") {
                            controller.screen = .today
                        }
                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent))

                        Button {
                            Task { await controller.startStudyActivity(nextActivity) }
                        } label: {
                            let labelText: String = {
                                if controller.isLaunchingStudyActivity { return "正在进入…" }
                                if nextActivity.stepKey == controller.activeStudyActivity?.stepKey {
                                    return "继续：\(nextActivity.title)（剩\(nextActivity.remainingCount)词）"
                                }
                                return "下一项：\(nextActivity.title)"
                            }()
                            Label(labelText, systemImage: "arrow.right")
                                .lineLimit(1)
                        }
                        .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent))
                        .disabled(controller.isLaunchingStudyActivity)
                    } else {
                        Button("返回英文日历") {
                            controller.screen = .calendar
                        }
                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent))

                        Button {
                            controller.screen = .today
                        } label: {
                            Label("返回今日学习", systemImage: "checkmark.circle")
                        }
                        .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent))
                    }
                } else {
                    Button("返回英文日历") {
                        controller.screen = .calendar
                    }
                    .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent))
                }
            }
        }
        .frame(maxWidth: .infinity)
        .xiaoyaPaperCard(cornerRadius: 20, padding: 28)
    }
}
