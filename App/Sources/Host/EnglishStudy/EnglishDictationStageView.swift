import AppKit
import SwiftUI
import XiaoyaCore
import XiaoyaPlatform
import XiaoyaUI

struct EnglishDictationStageView: View {
    @ObservedObject var controller: EnglishStudyController
    let accent: Color

    @State private var keyMonitor: Any?

    var body: some View {
        Group {
            switch controller.dictationPhase {
            case .setup:
                setupView
            case .writing:
                writingView
            case .checking:
                checkingView
            case .completed:
                completedView
            }
        }
        .onAppear { installKeyMonitor() }
        .onDisappear { removeKeyMonitor() }
    }

    private var setupView: some View {
        VStack(spacing: 22) {
            Image(systemName: "eye.slash")
                .font(XiaoyaType.rounded(24, weight: .medium))
                .foregroundStyle(XiaoyaAccentContrast(accent).onPaper)
                .frame(width: 48, height: 48)
                .background(accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))

            VStack(spacing: 6) {
                Text("纸上防偷看默写")
                    .font(XiaoyaType.rounded(XiaoyaType.pageTitle, weight: .bold))
                    .foregroundStyle(XiaoyaPalette.ink)
                Text("拿出纸笔写下编号。不会写的词只写编号，不写单词；按空格进入下一个，按 → 标为不会。")
                    .font(XiaoyaType.rounded(XiaoyaType.body))
                    .foregroundStyle(XiaoyaPalette.secondaryInk)
                    .multilineTextAlignment(.center)
            }

            HStack(spacing: 6) {
                modeToggleButton(id: "zh", title: "念中文（看中文写英文）")
                modeToggleButton(id: "en", title: "念英文（听美音写英文）")
            }
            .padding(4)
            .background(XiaoyaPalette.subtleSurface, in: Capsule())

            let due = controller.paperActivities.reduce(0) { $0 + $1.remainingCount }
            Text(due > 0 ? "今日待默写 \(due) 词 · 自动播报 \(controller.settings.ttsRepeats) 遍 · 空格下一题 · → 不会 · R 键重播" : "今日待默写已清空 · 也可从「全部词库」挑单元开默")
                .font(XiaoyaType.rounded(XiaoyaType.caption))
                .foregroundStyle(XiaoyaPalette.secondaryInk)

            if let activity = controller.paperActivities.first {
                if let mode = activity.promptMode, activity.isPlan {
                    Text("本计划按指定模式播报\(mode == "en" ? "英文" : "中文")")
                        .font(XiaoyaType.rounded(XiaoyaType.caption))
                }
                Button {
                    Task { await controller.startTodayPaperDictation() }
                } label: {
                    Label("开始纸上默写", systemImage: "pencil.and.outline")
                }
                .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent))
            } else {
                Button {
                    controller.screen = .cards
                } label: {
                    Label("去词库选词开默", systemImage: "books.vertical")
                }
                .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent))
            }
        }
        .frame(maxWidth: 680)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 44)
        .padding(.horizontal, 28)
        .xiaoyaPaperCard(cornerRadius: 20, padding: 28)
    }

    private func modeToggleButton(id: String, title: String) -> some View {
        let active = controller.dictationPromptMode == id
        return Button {
            controller.dictationPromptMode = id
        } label: {
            Text(title)
                .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: active ? .semibold : .medium))
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .foregroundStyle(active ? XiaoyaAccentContrast(accent).onPaper : XiaoyaPalette.secondaryInk)
                .background(active ? XiaoyaPalette.cardSurface : .clear, in: Capsule())
        }
        .buttonStyle(PlainDictationButtonStyle())
    }

    private var writingView: some View {
        let total = max(1, controller.dictationQueue.count)
        let curr = controller.dictationIndex < controller.dictationQueue.count
            ? controller.dictationQueue[controller.dictationIndex]
            : nil
        let fraction = Double(controller.dictationIndex + 1) / Double(total)

        return VStack(spacing: 24) {
            HStack {
                HStack(spacing: 8) {
                    if controller.isWrongOnlyDictationRetry {
                        Text("只默错词")
                            .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                            .foregroundStyle(XiaoyaPalette.statusCoral)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(XiaoyaPalette.statusCoral.opacity(0.12), in: Capsule())
                    }
                    Text("\(controller.activeSessionTitle.isEmpty ? "防偷看模式" : controller.activeSessionTitle) · \(controller.dictationPromptMode == "zh" ? "念中文" : "念英文")")
                        .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .medium))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                }
                Spacer()
                Button("提前结束并核对答案") {
                    controller.enterDictationCheck()
                }
                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
            }

            XiaoyaProgressTrack(value: fraction, total: 1, accent: accent)

            Text(String(format: "%02d / %02d", controller.dictationIndex + 1, total))
                .font(XiaoyaType.rounded(54, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(XiaoyaAccentContrast(accent).onPaper)

            if let word = curr {
                if controller.dictationPromptMode == "zh" {
                    VStack(spacing: 8) {
                        Text("请写出对应的英文单词")
                            .font(XiaoyaType.rounded(XiaoyaType.caption))
                            .foregroundStyle(XiaoyaPalette.tertiaryInk)
                        Text(word.zhSummary.isEmpty ? "（请听发音）" : word.zhSummary)
                            .font(XiaoyaType.rounded(30, weight: .bold))
                            .foregroundStyle(XiaoyaPalette.ink)
                        Text("\(word.primaryPos) · 英文拼写与音标已隐藏")
                            .font(XiaoyaType.rounded(XiaoyaType.caption))
                            .foregroundStyle(XiaoyaPalette.secondaryInk)
                        Button {
                            controller.replayCurrentDictationPrompt()
                        } label: {
                            Label("重播中文报题 (R)", systemImage: "speaker.wave.2")
                        }
                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                    }
                    .padding(.vertical, 10)
                } else {
                    VStack(spacing: 12) {
                        Text("请听美式发音，在纸上对应编号写出英文")
                            .font(XiaoyaType.rounded(XiaoyaType.body))
                            .foregroundStyle(XiaoyaPalette.secondaryInk)
                        Button {
                            controller.replayCurrentDictationPrompt()
                        } label: {
                            Label("重播美音 (R)", systemImage: "speaker.wave.2")
                        }
                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent))
                    }
                    .padding(.vertical, 10)
                }
            }

            HStack(spacing: 12) {
                Button("不会 · 只写编号 (→)") {
                    controller.advanceDictation(markSkipped: true)
                }
                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent))

                Button(controller.dictationIndex < total - 1 ? "写好了，下一个 (Space)" : "完成书写，核对答案") {
                    controller.advanceDictation(markSkipped: false)
                }
                .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent))
            }
        }
        .frame(maxWidth: 720)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 32)
        .padding(.horizontal, 28)
        .xiaoyaPaperCard(cornerRadius: 20, padding: 28)
    }

    private var checkingView: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("核对答案")
                        .font(XiaoyaType.rounded(XiaoyaType.pageTitle, weight: .bold))
                        .foregroundStyle(XiaoyaPalette.ink)
                    Text(
                        controller.settings.masteryRule == "ebbinghaus_7"
                            ? "对照纸上编号逐题勾选；默对按艾宾浩斯复习曲线推进，写错进入错词 7 次巩固曲线"
                            : "对照纸上编号逐题勾选；首次默对直接标为「已会」，写错进入艾宾浩斯复习曲线"
                    )
                        .font(XiaoyaType.rounded(XiaoyaType.subhead))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                }
                Spacer()
                Button {
                    openPhotoCapture()
                } label: {
                    Label(
                        controller.dictationPhotoPages.isEmpty ? "拍照批改 (AI)" : "补拍或换页",
                        systemImage: "camera.fill"
                    )
                }
                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, emphasized: controller.dictationAIGradeItems.isEmpty))
                .disabled(
                    controller.isGradingDictationPhoto
                    || controller.isSubmittingDictation
                    || controller.unattemptedCount > 0
                )

                Button(controller.isSubmittingDictation ? "提交中..." : "提交默写结果") {
                    Task { await controller.submitDictation() }
                }
                .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent))
                .disabled(!controller.canSubmitDictation)
            }

            if controller.unattemptedCount > 0 {
                HStack {
                    Text("还有 \(controller.unattemptedCount) 题未完成，答完后再提交。现在退出，今日任务将保留。")
                    Spacer()
                    Button("继续默写") { controller.continueDictation() }
                        .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent))
                }
            } else if controller.draft.results.count < controller.dictationQueue.count {
                Text("请核对剩余 \(controller.dictationQueue.count - controller.draft.results.count) 题，逐题选择写对或写错。")
                    .foregroundStyle(XiaoyaPalette.secondaryInk)
            }

            if controller.isGradingDictationPhoto || controller.dictationPhotoError != nil || !controller.dictationAIGradeItems.isEmpty || !controller.dictationPhotoPages.isEmpty {
                photoGradingStatusStrip
            }

            VStack(spacing: 0) {
                ForEach(Array(controller.dictationQueue.enumerated()), id: \.element.id) { idx, word in
                    if controller.draft.attempted.contains(word.id) {
                        checkedRow(index: idx, word: word)
                    } else {
                        Text("\(idx + 1)　未完成 · 继续默写后核对")
                            .foregroundStyle(XiaoyaPalette.secondaryInk)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, 12)
                    }
                    if idx < controller.dictationQueue.count - 1 {
                        XiaoyaHairlineDivider()
                    }
                }
            }
            .xiaoyaPaperCard(cornerRadius: 18, padding: 20)
        }
    }

    private func checkedRow(index idx: Int, word: EnglishWordItem) -> some View {
        let isSkipped = controller.draft.skipped.contains(word.id)
        let isWrong = controller.draft.results[word.id] == "wrong"
        let isCorrect = controller.draft.results[word.id] == "correct"
        return HStack(spacing: 14) {
            Text(String(format: "%02d", idx + 1))
                .font(XiaoyaType.mono(XiaoyaType.body, weight: .semibold))
                .foregroundStyle(XiaoyaPalette.tertiaryInk)
                .frame(width: 32, alignment: .leading)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    EnglishWordWithSyllablesView(
                        word: word.word,
                        chunks: word.displayChunks,
                        accent: accent,
                        wordFontSize: XiaoyaType.sectionTitle,
                        syllableSize: .mini
                    )
                    if !isWrong && !isCorrect {
                        Text("待核对").foregroundStyle(XiaoyaPalette.statusAmber)
                    }
                    if isSkipped {
                        Text("已标不会")
                            .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .medium))
                            .foregroundStyle(XiaoyaPalette.statusCoral)
                    }
                }
                Text("\(word.phoneticUs) · \(word.primaryPos) \(word.zhSummary)")
                    .font(XiaoyaType.rounded(XiaoyaType.caption))
                    .foregroundStyle(XiaoyaPalette.secondaryInk)
                if let ai = controller.dictationAIGradeItems[word.id] {
                    HStack(spacing: 6) {
                        Text("AI 识别：\(ai.recognizedText)")
                            .font(XiaoyaType.mono(XiaoyaType.caption, weight: .medium))
                            .foregroundStyle(ai.isWrong == true ? XiaoyaPalette.statusCoral : XiaoyaPalette.secondaryInk)
                        if ai.isWrong == true && !ai.reason.isEmpty {
                            Text("· \(ai.reason)")
                                .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .medium))
                                .foregroundStyle(XiaoyaPalette.statusCoral)
                        }
                        if let pageIdx = ai.pageIndex, controller.dictationPhotoPages.count > 1 {
                            Text("· 第 \(pageIdx + 1) 页")
                                .font(XiaoyaType.rounded(XiaoyaType.caption))
                                .foregroundStyle(XiaoyaPalette.tertiaryInk)
                        }
                    }
                }
            }

            Spacer()

            Button {
                controller.speakWord(word.word)
            } label: {
                Image(systemName: "speaker.wave.2")
            }
            .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))

            HStack(spacing: 0) {
                Button("写对") {
                    controller.markDictation(word.id, wrong: false)
                }
                .font(XiaoyaType.rounded(XiaoyaType.caption, weight: isCorrect ? .semibold : .medium))
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .foregroundStyle(isCorrect ? XiaoyaAccentContrast(accent).onPaper : XiaoyaPalette.secondaryInk)
                .background(isCorrect ? accent.opacity(0.14) : .clear)

                Button("写错") {
                    controller.markDictation(word.id, wrong: true)
                }
                .font(XiaoyaType.rounded(XiaoyaType.caption, weight: isWrong ? .semibold : .medium))
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .foregroundStyle(isWrong ? XiaoyaPalette.statusCoral : XiaoyaPalette.secondaryInk)
                .background(isWrong ? XiaoyaPalette.statusCoral.opacity(0.13) : .clear)
            }
            .buttonStyle(PlainDictationButtonStyle())
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(XiaoyaPalette.strongHairline, lineWidth: 1)
            )
        }
        .padding(.vertical, 12)
        .disabled(controller.isSubmittingDictation)
    }

    private var completedView: some View {
        let sum = controller.dictationSummary
        let wrongWords = sum?.wrongWords ?? []
        let nextActivity = controller.nextTodayStudyActivityAfterCurrent
        let heading: String = {
            guard let sum else { return "本轮默写已提交" }
            if sum.isWrongOnlyRetry {
                return sum.wrong == 0 ? "本次错词全部默对啦" : "本轮错词重默已提交"
            }
            return sum.wrong == 0 ? "本轮默写全对啦" : "本轮默写已提交"
        }()

        return VStack(spacing: 18) {
            Text(heading)
                .font(XiaoyaType.rounded(XiaoyaType.pageTitle, weight: .bold))
                .foregroundStyle(XiaoyaPalette.ink)
            if let sum {
                if sum.isWrongOnlyRetry {
                    Text(
                        sum.wrong == 0
                            ? "重默 \(sum.total) 个错词全部写对，当场巩固记忆更牢（仍保留明日艾宾浩斯复习）"
                            : "错词重默 \(sum.total) 词 · 写对 \(sum.correct) 词 · 仍有 \(sum.wrong) 词写错，可继续只默这 \(sum.wrong) 词"
                    )
                    .font(XiaoyaType.rounded(XiaoyaType.body))
                    .foregroundStyle(XiaoyaPalette.secondaryInk)
                    .multilineTextAlignment(.center)
                } else {
                    Text("共 \(sum.total) 词 · 写对 \(sum.correct) 词 · 写错 \(sum.wrong) 词 · 新晋「已会」\(sum.newlyMastered) 词")
                        .font(XiaoyaType.rounded(XiaoyaType.body))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                }
                if let reward = sum.reward, reward.hasVisibleReward {
                    EnglishRewardStripView(reward: reward, accent: accent)
                        .padding(.horizontal, 12)
                }
            }

            if !wrongWords.isEmpty {
                XiaoyaHairlineDivider()

                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("本次写错（\(wrongWords.count) 词）· 可当场只默错词加深记忆")
                            .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .semibold))
                            .foregroundStyle(XiaoyaPalette.statusCoral)
                        Spacer()
                        if let firstWrong = wrongWords.first {
                            Button {
                                controller.dictationPhase = .setup
                                controller.selectWord(firstWrong)
                                controller.screen = .cards
                            } label: {
                                Label("去词卡查看", systemImage: "books.vertical")
                            }
                            .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                        }
                    }

                    ScrollView(.vertical, showsIndicators: wrongWords.count > 4) {
                        VStack(spacing: 0) {
                            ForEach(Array(wrongWords.enumerated()), id: \.element.id) { idx, word in
                                HStack(spacing: 12) {
                                    EnglishWordWithSyllablesView(
                                        word: word.word,
                                        chunks: word.displayChunks,
                                        accent: accent,
                                        wordFontSize: XiaoyaType.body,
                                        syllableSize: .mini
                                    )
                                    if !word.phoneticUs.isEmpty {
                                        Text(word.phoneticUs)
                                            .font(XiaoyaType.mono(XiaoyaType.caption, weight: .regular))
                                            .foregroundStyle(XiaoyaPalette.tertiaryInk)
                                    }
                                    Text("\(word.primaryPos)\(word.primaryPos.isEmpty ? "" : " ")\(word.zhSummary)")
                                        .font(XiaoyaType.rounded(XiaoyaType.subhead))
                                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                                        .lineLimit(1)
                                    Spacer()
                                    Button {
                                        controller.speakWord(word.word)
                                    } label: {
                                        Image(systemName: "speaker.wave.2")
                                    }
                                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                                }
                                .padding(.vertical, 8)
                                if idx < wrongWords.count - 1 {
                                    XiaoyaHairlineDivider()
                                }
                            }
                        }
                    }
                    .frame(maxHeight: wrongWords.count > 4 ? 220 : nil)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            HStack(spacing: 12) {
                Button("返回今日学习") {
                    controller.dictationPhase = .setup
                    controller.screen = .today
                }
                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent))

                if let nextActivity {
                    if !wrongWords.isEmpty {
                        Button {
                            Task { await controller.retryWrongDictationWords() }
                        } label: {
                            Label(
                                controller.isStartingWrongRedictation ? "正在开场…" : "只默这 \(wrongWords.count) 个错词",
                                systemImage: "arrow.counterclockwise"
                            )
                        }
                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, emphasized: true))
                        .disabled(controller.isStartingWrongRedictation || controller.isLaunchingStudyActivity)
                    } else {
                        Button("再默一轮") {
                            controller.resetDictation()
                        }
                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent))
                    }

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
                    .disabled(controller.isLaunchingStudyActivity || controller.isStartingWrongRedictation)
                } else if !wrongWords.isEmpty {
                    Button {
                        Task { await controller.retryWrongDictationWords() }
                    } label: {
                        Label(
                            controller.isStartingWrongRedictation ? "正在开场…" : "只默这 \(wrongWords.count) 个错词",
                            systemImage: "arrow.counterclockwise"
                        )
                    }
                    .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent))
                    .disabled(controller.isStartingWrongRedictation)
                } else {
                    Button("再默一轮") {
                        controller.resetDictation()
                    }
                    .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent))
                }
            }
        }
        .frame(maxWidth: 720)
        .frame(maxWidth: .infinity)
        .padding(.vertical, wrongWords.isEmpty ? 48 : 30)
        .padding(.horizontal, 24)
        .xiaoyaPaperCard(cornerRadius: 20, padding: 24)
    }

    private func installKeyMonitor() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak controller] event in
            guard let controller else { return event }
            guard controller.screen == .dictation, controller.dictationPhase == .writing else { return event }
            guard !event.isARepeat else { return nil }
            if event.keyCode == 49 { // Space
                Task { @MainActor in controller.advanceDictation(markSkipped: false) }
                return nil
            }
            let navModifiers = event.modifierFlags.intersection([.command, .control, .option])
            if event.keyCode == 124 && navModifiers.isEmpty { // Right Arrow (→) -> mark "不会"
                Task { @MainActor in controller.advanceDictation(markSkipped: true) }
                return nil
            }
            if event.charactersIgnoringModifiers?.lowercased() == "r" {
                Task { @MainActor in
                    controller.replayCurrentDictationPrompt()
                }
                return nil
            }
            return event
        }
    }

    private func openPhotoCapture() {
        controller.openPhotoGradingWorkbench()
    }

    private var photoGradingStatusStrip: some View {
        HStack(spacing: 12) {
            if !controller.dictationPhotoPages.isEmpty {
                HStack(spacing: 6) {
                    ForEach(Array(controller.dictationPhotoPages.enumerated()), id: \.offset) { _, data in
                        if let nsImg = NSImage(data: data) {
                            Image(nsImage: nsImg)
                                .resizable()
                                .scaledToFill()
                                .frame(width: 44, height: 34)
                                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .strokeBorder(XiaoyaPalette.strongHairline, lineWidth: 0.75)
                                )
                        }
                    }
                }
            }

            if controller.isGradingDictationPhoto {
                ProgressView().controlSize(.small)
                Text("正在识别第 \(controller.dictationPhotoPages.count) 页手写英文…")
                    .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .medium))
                    .foregroundStyle(XiaoyaPalette.secondaryInk)
            } else if let err = controller.dictationPhotoError {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(XiaoyaPalette.statusCoral)
                Text(err)
                    .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .medium))
                    .foregroundStyle(XiaoyaPalette.statusCoral)
                    .lineLimit(2)
            } else if controller.dictationAIOverallComment != nil {
                let wrongCount = controller.dictationAIGradeItems.values.filter { $0.isWrong == true }.count
                let rightCount = controller.dictationAIGradeItems.count - wrongCount
                VStack(alignment: .leading, spacing: 2) {
                    Text("AI 已识别 \(controller.dictationAIGradeItems.count)/\(controller.dictationQueue.count) 词 · 对 \(rightCount) · 错 \(wrongCount)（核对无误后点右侧提交）")
                        .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                        .foregroundStyle(XiaoyaPalette.ink)
                    if let comment = controller.dictationAIOverallComment, !comment.isEmpty {
                        Text(comment)
                            .font(XiaoyaType.rounded(XiaoyaType.caption))
                            .foregroundStyle(XiaoyaPalette.secondaryInk)
                            .lineLimit(2)
                    }
                }
            }

            Spacer()

            if !controller.isSubmittingDictation && !controller.isGradingDictationPhoto && !controller.dictationPhotoPages.isEmpty {
                if controller.dictationPhotoError != nil {
                    Button("重试识别") {
                        controller.regradeDictationPhotos()
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                }
                Button("清除重拍") {
                    controller.clearDictationPhotoGrading()
                }
                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(accent.opacity(0.06), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(accent.opacity(0.2), lineWidth: 0.8)
        )
    }

    private func removeKeyMonitor() {
        if let monitor = keyMonitor {
            NSEvent.removeMonitor(monitor)
            keyMonitor = nil
        }
    }
}

private struct PlainDictationButtonStyle: ButtonStyle {
    @State private var hovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.78 : (hovered ? 0.92 : 1.0))
            .xiaoyaPointerHover { hovered = $0 }
    }
}
