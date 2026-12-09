import AppKit
import SwiftUI
import XiaoyaCore
import XiaoyaPlatform

/// Pure-kid floating Liquid Glass native overlay for 「小芽语文 · 默写与练字」.
/// Design mandate: ZERO sidebar, ZERO parent lock/management buttons, ZERO admin jargon.
/// Strictly reuses `xiaoyaLiquidGlass`, `XiaoyaMotion`, `xiaoyaPointerHover`, `HanziWritingMatView`, and `HanziStepGridView`.
@MainActor
struct NativeChineseStudyOverlay: View {
    @ObservedObject var controller: ChineseStudyController
    let accent: Color
    let onClose: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let ink = Color(red: 0.078, green: 0.208, blue: 0.176)
    private let muted = Color(red: 0.357, green: 0.455, blue: 0.412)
    private let forestGreen = Color(red: 0.122, green: 0.478, blue: 0.361)
    private let warmAmber = Color(red: 0.85, green: 0.51, blue: 0.16)
    private let coralRed = Color(red: 0.85, green: 0.32, blue: 0.32)

    var body: some View {
        ZStack {
            Color.black.opacity(0.24)
                .ignoresSafeArea()
                .onTapGesture { closeOverlay() }

            VStack(spacing: 0) {
                headerBar
                Divider().opacity(0.35)

                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 18) {
                        switch controller.screen {
                        case .home:
                            homeView
                        case .dictation:
                            dictationView
                        case .handwriting:
                            handwritingView
                        }
                    }
                    .padding(.horizontal, 26)
                    .padding(.vertical, 22)
                    .frame(maxWidth: 780)
                    .frame(maxWidth: .infinity)
                }
            }
            .frame(maxWidth: 920, maxHeight: 700)
            .xiaoyaLiquidGlass(in: RoundedRectangle(cornerRadius: 28, style: .continuous))
            .shadow(color: .black.opacity(0.22), radius: 28, y: 12)
            .padding(24)
            .overlay(alignment: .bottom) {
                if let banner = controller.statusBanner {
                    Text(banner)
                        .font(.system(size: 13.5, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 10)
                        .background(ink, in: Capsule())
                        .shadow(color: .black.opacity(0.18), radius: 12, y: 5)
                        .padding(.bottom, 40)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
        }
        .animation(XiaoyaMotion.resolve(XiaoyaMotion.panel, reduceMotion: reduceMotion), value: controller.screen)
        .animation(XiaoyaMotion.resolve(XiaoyaMotion.micro, reduceMotion: reduceMotion), value: controller.statusBanner)
        .sheet(item: strokeSheetBinding) { target in
            ChineseStudyStrokeSheet(wordText: target.word) {
                controller.inspectingStrokeWord = nil
            }
        }
        .sheet(isPresented: $controller.showWorksheetPrintSheet) {
            ChineseStudyWorksheetPreviewSheet(
                items: controller.todayDictationItems,
                day: controller.snapshot.day,
                fixRuleHint: controller.activeYesterdayFix?.fixChar.tomorrowRule,
                onDismiss: { controller.showWorksheetPrintSheet = false }
            )
        }
        .task {
            await controller.loadAndRefresh()
        }
        .onDisappear {
            controller.cleanupOnClose()
        }
        .onKeyPress(.space) {
            guard controller.screen == .dictation, controller.dictationPhase == .speak else { return .ignored }
            if controller.snapshot.rules.dictationAdvanceMode == .manual {
                controller.moveToNextWord()
            } else {
                controller.togglePlayOrSpeakCurrent()
            }
            return .handled
        }
    }

    private struct StrokeSheetTarget: Identifiable {
        let word: String
        var id: String { word }
    }

    private var strokeSheetBinding: Binding<StrokeSheetTarget?> {
        Binding(
            get: { controller.inspectingStrokeWord.map(StrokeSheetTarget.init(word:)) },
            set: { controller.inspectingStrokeWord = $0?.word }
        )
    }

    private func closeOverlay() {
        controller.cleanupOnClose()
        onClose()
    }

    // MARK: - Minimal Pure-Kid Header

    private var headerBar: some View {
        HStack(spacing: 12) {
            if controller.screen != .home {
                Button {
                    controller.stopDictationPlayback()
                    controller.stopVoiceNoteCapture()
                    controller.screen = .home
                } label: {
                    Label("返回", systemImage: "chevron.left")
                        .font(.system(size: 14, weight: .bold, design: .rounded))
                        .foregroundStyle(ink)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Color.white.opacity(0.75), in: Capsule())
                }
                .buttonStyle(.plain)
                .xiaoyaPointerHover()
            }

            HStack(spacing: 9) {
                Text("芽")
                    .font(.custom("STKaiti", size: 19).weight(.bold))
                    .foregroundStyle(.white)
                    .frame(width: 32, height: 32)
                    .background(
                        LinearGradient(colors: [forestGreen, Color(red: 0.25, green: 0.78, blue: 0.60)], startPoint: .topLeading, endPoint: .bottomTrailing),
                        in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                    )
                Text("小芽语文")
                    .font(.system(size: 16.5, weight: .heavy, design: .rounded))
                    .foregroundStyle(ink)
            }

            Spacer()

            Text(controller.snapshot.day.rawValue)
                .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                .foregroundStyle(muted)
                .padding(.horizontal, 11)
                .padding(.vertical, 5)
                .background(Color.black.opacity(0.05), in: Capsule())

            Button {
                closeOverlay()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 12.5, weight: .bold))
                    .foregroundStyle(muted)
                    .frame(width: 28, height: 28)
                    .background(Color.black.opacity(0.06), in: Circle())
            }
            .buttonStyle(.plain)
            .xiaoyaPointerHover()
            .keyboardShortcut(.escape, modifiers: [])
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 14)
    }

    // MARK: - Screen 1: Pure Kid Home (3 Big Quest Cards)

    private var homeView: some View {
        VStack(spacing: 16) {
            // Sprout Progress Hero
            HStack(spacing: 16) {
                sproutBadge(done: controller.completedHomeTasks, total: controller.totalHomeTasks)

                VStack(alignment: .leading, spacing: 4) {
                    Text(
                        controller.completedHomeTasks >= controller.totalHomeTasks
                            ? "太棒啦！今天的小芽开花啦！"
                            : (controller.completedHomeTasks == 0
                                ? "嗨！今天只要做 \(controller.totalHomeTasks) 件小事"
                                : "加油！已经完成 \(controller.completedHomeTasks) 件啦")
                    )
                    .font(.system(size: 21, weight: .heavy, design: .rounded))
                    .foregroundStyle(ink)

                    Text(
                        controller.completedHomeTasks >= controller.totalHomeTasks
                            ? "今天的练字和听写全部搞定，快去休息吧～"
                            : "每做完 1 件，左边的小芽就会长高一截"
                    )
                    .font(.system(size: 13.5, weight: .medium, design: .rounded))
                    .foregroundStyle(muted)
                }

                Spacer()

                HStack(spacing: 8) {
                    ForEach(0..<controller.totalHomeTasks, id: \.self) { idx in
                        Circle()
                            .fill(idx < controller.completedHomeTasks ? forestGreen : Color.black.opacity(0.12))
                            .frame(width: 13, height: 13)
                    }
                }
            }
            .padding(18)
            .background(Color.white.opacity(0.86), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(forestGreen.opacity(0.24), lineWidth: 1.5))

            // Parent encouragement card if parent reviewed today
            if controller.snapshot.todayHandwriting.parentReviewed,
               !controller.snapshot.todayHandwriting.parentNote.isEmpty {
                let pScore = controller.snapshot.todayHandwriting.parentTotal ?? controller.snapshot.todayHandwriting.selfScores.total
                HStack(spacing: 12) {
                    Image(systemName: "envelope.open.fill")
                        .font(.system(size: 20))
                        .foregroundStyle(Color(red: 0.24, green: 0.44, blue: 0.85))
                    Text("爸爸妈妈看了你今天的字（\(pScore)/25 分）：「\(controller.snapshot.todayHandwriting.parentNote)」")
                        .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(ink)
                    Spacer()
                }
                .padding(14)
                .background(Color(red: 0.94, green: 0.97, blue: 1.0), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }

            // Card 1: Yesterday's 1 fix char (auto-collapses cleanly on rest days!)
            if let fix = controller.activeYesterdayFix {
                HStack(spacing: 16) {
                    TianzigeBadge(char: fix.fixChar.char, size: 68)

                    VStack(alignment: .leading, spacing: 5) {
                        HStack(spacing: 8) {
                            Text("先练 1 个字：「\(fix.fixChar.char)」")
                                .font(.system(size: 18, weight: .heavy, design: .rounded))
                                .foregroundStyle(ink)
                            pillTag(fix.practicedToday ? "写完啦 ✓" : "写 \(fix.fixChar.practiceCount) 遍", tint: fix.practicedToday ? forestGreen : warmAmber)
                        }
                        Text(fix.fixChar.howToFix)
                            .font(.system(size: 13.5, weight: .medium, design: .rounded))
                            .foregroundStyle(muted)
                    }

                    Spacer()

                    Button("看怎么写") {
                        controller.inspectingStrokeWord = fix.fixChar.char
                    }
                    .buttonStyle(.bordered)
                    .xiaoyaPointerHover()

                    Button(fix.practicedToday ? "写完啦 ✓" : "我写完啦！") {
                        controller.toggleYesterdayFixDone()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(fix.practicedToday ? forestGreen : warmAmber)
                    .xiaoyaPointerHover()
                }
                .padding(18)
                .background(
                    fix.practicedToday ? Color(red: 0.94, green: 0.985, blue: 0.96) : Color(red: 1.0, green: 0.98, blue: 0.93),
                    in: RoundedRectangle(cornerRadius: 22, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .stroke((fix.practicedToday ? forestGreen : warmAmber).opacity(0.28), lineWidth: 1.5)
                )
            }

            // Card 2: Daily Paper-Pencil Dictation
            let dictCount = controller.todayDictationItems.count
            let dictDone = controller.snapshot.todaySession.submitted
            HStack(spacing: 16) {
                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(dictDone ? forestGreen : forestGreen.opacity(0.12))
                        .frame(width: 48, height: 48)
                    Image(systemName: dictDone ? "checkmark" : "speaker.wave.2.fill")
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(dictDone ? .white : forestGreen)
                }

                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 8) {
                        Text("听写 \(dictCount) 个词")
                            .font(.system(size: 18, weight: .heavy, design: .rounded))
                            .foregroundStyle(ink)
                        pillTag(dictDone ? "完成啦 ✓" : "拿好铅笔和本子", tint: dictDone ? forestGreen : muted)
                    }
                    Text("小芽慢慢读给你听，写完对一下答案")
                        .font(.system(size: 13.5, weight: .medium, design: .rounded))
                        .foregroundStyle(muted)
                    if !controller.todayCheckinLessonTitles.isEmpty {
                        Text("今天还有「\(controller.todayCheckinLessonTitles.joined(separator: "、"))」由爸爸妈妈报词哦")
                            .font(.system(size: 12.5, weight: .bold, design: .rounded))
                            .foregroundStyle(warmAmber)
                    }
                }

                Spacer()

                Button("打印默写纸") {
                    controller.showWorksheetPrintSheet = true
                }
                .buttonStyle(.plain)
                .font(.system(size: 13, weight: .bold, design: .rounded))
                .foregroundStyle(muted)
                .padding(.horizontal, 8)
                .xiaoyaPointerHover()

                Button(dictDone ? "再听一遍" : "开始听写") {
                    controller.startDictation()
                }
                .buttonStyle(.borderedProminent)
                .tint(forestGreen)
                .controlSize(.large)
                .xiaoyaPointerHover()
            }
            .padding(18)
            .background(dictDone ? Color(red: 0.94, green: 0.985, blue: 0.96) : Color.white.opacity(0.92), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke((dictDone ? forestGreen : ink).opacity(dictDone ? 0.28 : 0.08), lineWidth: 1.5))

            // Card 3: 5-Minute Handwriting Self-Check
            let hw = controller.snapshot.todayHandwriting
            HStack(spacing: 16) {
                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(hw.selfSubmitted ? forestGreen : forestGreen.opacity(0.12))
                        .frame(width: 48, height: 48)
                    Image(systemName: hw.selfSubmitted ? "checkmark" : "pencil.and.outline")
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(hw.selfSubmitted ? .white : forestGreen)
                }

                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 8) {
                        Text("写字小检查")
                            .font(.system(size: 18, weight: .heavy, design: .rounded))
                            .foregroundStyle(ink)
                        pillTag(hw.selfSubmitted ? "自评 \(hw.selfScores.total)/25 分 ✓" : "对着作业本 · 5 分钟", tint: hw.selfSubmitted ? forestGreen : muted)
                    }
                    Text(hw.selfSubmitted ? "已经发给爸爸妈妈的小芽后台啦！" : "摊开今天的作业本，给自己打打分、夸 2 个好字、挑 1 个明天改")
                        .font(.system(size: 13.5, weight: .medium, design: .rounded))
                        .foregroundStyle(muted)
                }

                Spacer()

                Button(hw.selfSubmitted ? "看看我的表" : "开始打分") {
                    controller.startHandwritingCheck()
                }
                .buttonStyle(.borderedProminent)
                .tint(forestGreen)
                .controlSize(.large)
                .xiaoyaPointerHover()
            }
            .padding(18)
            .background(hw.selfSubmitted ? Color(red: 0.94, green: 0.985, blue: 0.96) : Color.white.opacity(0.92), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke((hw.selfSubmitted ? forestGreen : ink).opacity(hw.selfSubmitted ? 0.28 : 0.08), lineWidth: 1.5))
        }
    }

    // MARK: - Screen 2: Paper-Pencil Dictation

    @ViewBuilder
    private var dictationView: some View {
        switch controller.dictationPhase {
        case .speak:
            dictationSpeakView
        case .grade:
            dictationGradeView
        case .summary:
            dictationSummaryView
        }
    }

    private var dictationSpeakView: some View {
        let queue = controller.dictationQueue
        let item = controller.currentDictationItem
        let isManual = controller.snapshot.rules.dictationAdvanceMode == .manual
        let dynamicPause = item.map { EbbinghausScheduler.dynamicPauseSeconds(for: $0.text, rules: controller.snapshot.rules) } ?? 10

        return VStack(spacing: 16) {
            HStack {
                ProgressView(value: Double(controller.currentIndex + 1), total: Double(max(1, queue.count)))
                    .tint(forestGreen)
                Text("\(min(controller.currentIndex + 1, max(1, queue.count))) / \(queue.count)")
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .foregroundStyle(muted)
            }

            VStack(spacing: 18) {
                Picker("报词方式", selection: Binding(
                    get: { controller.snapshot.rules.dictationAdvanceMode },
                    set: { controller.setAdvanceMode($0) }
                )) {
                    Text("写完按空格读下一个（推荐）").tag(DictationAdvanceMode.manual)
                    Text("自动连播（本词停 \(dynamicPause) 秒）").tag(DictationAdvanceMode.auto)
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 440)

                Text(
                    controller.pauseCountdownSeconds > 0
                        ? "慢慢写（还剩 \(controller.pauseCountdownSeconds) 秒）…"
                        : (controller.isAutoPlaying ? "小芽正在读…" : (isManual ? "点「读这个词」，写完按空格读下一个" : "点「开始自动读」，按字数动态停顿"))
                )
                .font(.system(size: 13.5, weight: .bold, design: .rounded))
                .foregroundStyle(muted)
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .background(Color.black.opacity(0.05), in: Capsule())

                Text(item?.pinyin ?? "")
                    .font(.system(size: 36, weight: .heavy, design: .rounded))
                    .foregroundStyle(forestGreen)

                Text(item?.text ?? "暂无词条")
                    .font(.custom("STKaiti", size: 74).weight(.bold))
                    .foregroundStyle(ink)
                    .blur(radius: controller.isWordMasked ? 20 : 0)
                    .opacity(controller.isWordMasked ? 0.16 : 1)
                    .animation(XiaoyaMotion.resolve(XiaoyaMotion.micro, reduceMotion: reduceMotion), value: controller.isWordMasked)

                Text(controller.snapshot.rules.playbackContext ? (item?.contextWord ?? "") : "")
                    .font(.system(size: 15.5, weight: .medium, design: .rounded))
                    .foregroundStyle(muted)
                    .frame(minHeight: 22)

                HStack(spacing: 12) {
                    Button("再读一遍") {
                        controller.speakCurrentWord(autoAdvanceAfter: false)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                    .xiaoyaPointerHover()

                    Button(isManual ? "读这个词" : (controller.isAutoPlaying ? "暂停连播" : "开始自动读")) {
                        controller.togglePlayOrSpeakCurrent()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(forestGreen)
                    .controlSize(.large)
                    .xiaoyaPointerHover()

                    Button(controller.currentIndex >= queue.count - 1 ? "去对答案 →" : "写完了·下一个 →") {
                        controller.moveToNextWord()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                    .xiaoyaPointerHover()
                }

                Divider().padding(.top, 6)

                HStack {
                    Button("← 上一个") { controller.moveToPreviousWord() }
                        .buttonStyle(.plain)
                        .foregroundStyle(muted)
                        .disabled(controller.currentIndex == 0)

                    Spacer()

                    Button(controller.isWordMasked ? "偷看 3 秒（会自动藏起来）" : "藏起来") {
                        controller.peekWordForThreeSeconds()
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 13.5, weight: .bold, design: .rounded))
                    .foregroundStyle(muted)
                    .xiaoyaPointerHover()

                    Spacer()

                    Button("写完啦，直接对答案 →") {
                        controller.stopDictationPlayback()
                        controller.dictationPhase = .grade
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 13.5, weight: .bold, design: .rounded))
                    .foregroundStyle(warmAmber)
                    .xiaoyaPointerHover()
                }
            }
            .padding(28)
            .frame(maxWidth: .infinity)
            .background(Color.white.opacity(0.92), in: RoundedRectangle(cornerRadius: 26, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).stroke(forestGreen.opacity(0.24), lineWidth: 1.5))
        }
    }

    private var dictationGradeView: some View {
        VStack(spacing: 16) {
            HStack {
                Text("先自己对答案：点一下写错的字（写对了就不用点）")
                    .font(.system(size: 17, weight: .heavy, design: .rounded))
                    .foregroundStyle(ink)
                Spacer()
                pillTag(
                    controller.wrongSelections.isEmpty ? "目前全对！" : "错 \(controller.wrongSelections.count) 个",
                    tint: controller.wrongSelections.isEmpty ? forestGreen : coralRed
                )
            }

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 155), spacing: 12)], spacing: 12) {
                ForEach(controller.dictationQueue) { item in
                    let isWrong = controller.wrongSelections.contains(item.text)
                    VStack(spacing: 6) {
                        Text(isWrong ? "✗ 写错了" : "✓ 写对啦")
                            .font(.system(size: 12, weight: .bold, design: .rounded))
                            .foregroundStyle(isWrong ? coralRed : forestGreen)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 3)
                            .background((isWrong ? Color.white : forestGreen.opacity(0.12)), in: Capsule())

                        Text(item.text)
                            .font(.custom("STKaiti", size: 34).weight(.bold))
                            .foregroundStyle(ink)

                        Text(item.pinyin)
                            .font(.system(size: 12.5, weight: .medium, design: .rounded))
                            .foregroundStyle(muted)

                        if isWrong {
                            Button("看怎么写") {
                                controller.inspectingStrokeWord = item.text
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity)
                    .background(isWrong ? coralRed.opacity(0.09) : Color.white.opacity(0.94), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .stroke(isWrong ? coralRed : forestGreen.opacity(0.26), lineWidth: 2)
                    )
                    .contentShape(Rectangle())
                    .onTapGesture { controller.toggleWrongSelection(for: item.text) }
                    .xiaoyaPointerHover()
                }
            }

            Button("对好啦！交给爸爸妈妈抽查") {
                controller.submitDictationGrading()
            }
            .buttonStyle(.borderedProminent)
            .tint(forestGreen)
            .controlSize(.large)
            .padding(.top, 6)
            .xiaoyaPointerHover()
        }
    }

    private var dictationSummaryView: some View {
        let summary = controller.lastDictationSummary ?? ChineseStudyDictationSummary(totalCount: 0, rightCount: 0, wrongWords: [])
        return VStack(spacing: 16) {
            Text("太棒啦！听写完成！")
                .font(.system(size: 24, weight: .heavy, design: .rounded))
                .foregroundStyle(ink)

            Text("一共写了 \(summary.totalCount) 个词，写对了 \(summary.rightCount) 个！小芽长大啦！")
                .font(.system(size: 15.5, weight: .semibold, design: .rounded))
                .foregroundStyle(muted)

            if !summary.wrongWords.isEmpty {
                Text("这 \(summary.wrongWords.count) 个词明天小芽再陪你练一遍，点一下看看怎么写：")
                    .font(.system(size: 13.5, weight: .medium, design: .rounded))
                    .foregroundStyle(muted)
                HStack(spacing: 8) {
                    ForEach(summary.wrongWords, id: \.self) { w in
                        Button("看「\(w)」怎么写") {
                            controller.inspectingStrokeWord = w
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(warmAmber)
                    }
                }
            }

            Button("回到今日小事") {
                controller.screen = .home
            }
            .buttonStyle(.borderedProminent)
            .tint(forestGreen)
            .controlSize(.large)
            .padding(.top, 8)
            .xiaoyaPointerHover()
        }
        .padding(32)
        .frame(maxWidth: .infinity)
        .background(Color.white.opacity(0.92), in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).stroke(forestGreen.opacity(0.28), lineWidth: 1.5))
    }

    // MARK: - Screen 3: Handwriting 25-Point 3-Step Kid Wizard

    private var handwritingView: some View {
        let draft = controller.snapshot.todayHandwriting
        let total = draft.selfScores.total

        return VStack(spacing: 16) {
            if controller.handwritingStep == 4 {
                VStack(spacing: 16) {
                    Text("交卷啦！已发给爸爸妈妈！")
                        .font(.system(size: 24, weight: .heavy, design: .rounded))
                        .foregroundStyle(ink)
                    Text("你给自己打了 \(total) / 25 分（5 分制 \(String(format: "%.1f", draft.selfScores.fivePointScale)) 分）")
                        .font(.system(size: 16, weight: .bold, design: .rounded))
                        .foregroundStyle(forestGreen)
                    if !draft.kidFixChar.char.isEmpty {
                        HStack(spacing: 14) {
                            TianzigeBadge(char: draft.kidFixChar.char, size: 50)
                            VStack(alignment: .leading, spacing: 3) {
                                Text("明天只改这一条：").font(.system(size: 13, weight: .bold, design: .rounded))
                                Text(draft.kidFixChar.tomorrowRule).font(.system(size: 14, weight: .medium, design: .rounded)).foregroundStyle(muted)
                            }
                        }
                        .padding(14)
                        .background(Color(red: 1.0, green: 0.98, blue: 0.93), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    HStack(spacing: 12) {
                        Button("回去改一下") { controller.handwritingStep = 1 }
                            .buttonStyle(.bordered)
                        Button("回到今日小事") { controller.screen = .home }
                            .buttonStyle(.borderedProminent)
                            .tint(forestGreen)
                            .controlSize(.large)
                    }
                }
                .padding(32)
                .frame(maxWidth: .infinity)
                .background(Color.white.opacity(0.92), in: RoundedRectangle(cornerRadius: 26, style: .continuous))
            } else {
                // Step bar
                HStack(spacing: 10) {
                    stepChip(index: 1, title: "① 五项打分")
                    stepChip(index: 2, title: "② 夸夸好字")
                    stepChip(index: 3, title: "③ 明天只改 1 个字")
                }

                // Multi-select homework type strip (no photo upload blocker!)
                HStack(spacing: 10) {
                    Text("对着桌上的纸质作业本打分")
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .foregroundStyle(muted)
                    Spacer()
                    ForEach(HomeworkTypeTag.allCases, id: \.self) { tag in
                        let selected = draft.homeworkTypes.contains(tag)
                        Button(selected ? "✓ \(label(for: tag))" : label(for: tag)) {
                            controller.toggleHomeworkType(tag)
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 12.5, weight: .bold, design: .rounded))
                        .foregroundStyle(selected ? forestGreen : muted)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 5)
                        .background(selected ? forestGreen.opacity(0.12) : Color.white.opacity(0.8), in: Capsule())
                        .overlay(Capsule().stroke(selected ? forestGreen : Color.black.opacity(0.12), lineWidth: 1))
                        .xiaoyaPointerHover()
                    }
                }
                .padding(12)
                .background(Color.white.opacity(0.76), in: RoundedRectangle(cornerRadius: 16, style: .continuous))

                if controller.handwritingStep == 1 {
                    handwritingStep1View
                } else if controller.handwritingStep == 2 {
                    handwritingStep2View
                } else {
                    handwritingStep3View
                }
            }
        }
    }

    private var handwritingStep1View: some View {
        let draft = controller.snapshot.todayHandwriting
        let total = draft.selfScores.total
        return VStack(spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("我的自评总分").font(.system(size: 12.5, weight: .semibold)).foregroundStyle(.white.opacity(0.88))
                    Text("\(total) / 25 分").font(.system(size: 28, weight: .heavy, design: .rounded)).foregroundStyle(.white)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text("5 分制：\(String(format: "%.1f", draft.selfScores.fivePointScale)) 分").font(.system(size: 14, weight: .bold, design: .rounded)).foregroundStyle(.white)
                    Text("3 周冲刺 \(String(format: "%.1f", controller.snapshot.goal.targetScore)) 分").font(.system(size: 12.5, weight: .medium)).foregroundStyle(.white.opacity(0.88))
                }
            }
            .padding(16)
            .background(LinearGradient(colors: [forestGreen, Color(red: 0.08, green: 0.42, blue: 0.31)], startPoint: .leading, endPoint: .trailing), in: RoundedRectangle(cornerRadius: 18, style: .continuous))

            ForEach(HandwritingDimension.allCases, id: \.self) { dim in
                let score = draft.selfScores.score(for: dim)
                let expanded = controller.expandedDimension == dim
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(dim.displayName)
                                    .font(.system(size: 16, weight: .heavy, design: .rounded))
                                    .foregroundStyle(ink)
                                Button(expanded ? "收起 ▴" : "小检查 ▾") {
                                    controller.expandedDimension = expanded ? nil : dim
                                }
                                .buttonStyle(.plain)
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(muted)
                            }
                            Text(kidHint(for: dim))
                                .font(.system(size: 12.5, weight: .medium, design: .rounded))
                                .foregroundStyle(muted)
                        }
                        Spacer()
                        HStack(spacing: 6) {
                            ForEach(1...5, id: \.self) { val in
                                let active = score == val
                                Button("\(val)") {
                                    controller.setSelfScore(val, for: dim)
                                }
                                .buttonStyle(.plain)
                                .font(.system(size: 15, weight: .heavy, design: .rounded))
                                .foregroundStyle(active ? .white : muted)
                                .frame(width: 40, height: 38)
                                .background(active ? scoreTint(val) : Color.white, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).stroke(active ? scoreTint(val) : Color.black.opacity(0.14), lineWidth: 1.4))
                                .xiaoyaPointerHover()
                            }
                        }
                    }

                    if expanded {
                        let checks = checkLabels(for: dim)
                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: 6) {
                            ForEach(0..<checks.count, id: \.self) { idx in
                                Toggle(checks[idx], isOn: Binding(
                                    get: { controller.dimChecks[dim]?[safe: idx] ?? false },
                                    set: { newVal in
                                        var arr = controller.dimChecks[dim] ?? Array(repeating: false, count: checks.count)
                                        if idx < arr.count { arr[idx] = newVal }
                                        controller.dimChecks[dim] = arr
                                    }
                                ))
                                .toggleStyle(.checkbox)
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(muted)
                            }
                        }
                        .padding(.top, 4)
                    }
                }
                .padding(14)
                .background(Color.white.opacity(0.94), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Color.black.opacity(0.08), lineWidth: 1))
            }

            HStack {
                Spacer()
                Button("下一步：夸夸好字 →") { controller.handwritingStep = 2 }
                    .buttonStyle(.borderedProminent)
                    .tint(forestGreen)
                    .controlSize(.large)
                    .xiaoyaPointerHover()
            }
            .padding(.top, 6)
        }
    }

    private var handwritingStep2View: some View {
        let praiseTags = ["占格稳", "字距舒服", "结构对", "主笔舒展"]
        return VStack(alignment: .leading, spacing: 14) {
            Text("找出今天写得最好的 2–3 个字")
                .font(.system(size: 18, weight: .heavy, design: .rounded))
                .foregroundStyle(ink)

            ForEach(controller.snapshot.todayHandwriting.bestChars.indices, id: \.self) { idx in
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 10) {
                        TextField("字", text: Binding(
                            get: {
                                guard controller.snapshot.todayHandwriting.bestChars.indices.contains(idx) else { return "" }
                                return controller.snapshot.todayHandwriting.bestChars[idx].char
                            },
                            set: {
                                guard controller.snapshot.todayHandwriting.bestChars.indices.contains(idx) else { return }
                                controller.snapshot.todayHandwriting.bestChars[idx].char = String($0.prefix(1))
                                controller.persistSnapshot()
                            }
                        ))
                        .font(.custom("STKaiti", size: 26).weight(.bold))
                        .multilineTextAlignment(.center)
                        .frame(width: 52, height: 46)
                        .background(Color.white, in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                        HStack(spacing: 6) {
                            ForEach(praiseTags, id: \.self) { tag in
                                let selected = controller.snapshot.todayHandwriting.bestChars.indices.contains(idx)
                                    && controller.snapshot.todayHandwriting.bestChars[idx].tag == tag
                                Button(tag) {
                                    guard controller.snapshot.todayHandwriting.bestChars.indices.contains(idx) else { return }
                                    controller.snapshot.todayHandwriting.bestChars[idx].tag = tag
                                    controller.persistSnapshot()
                                }
                                .buttonStyle(.plain)
                                .font(.system(size: 12.5, weight: .bold, design: .rounded))
                                .foregroundStyle(selected ? forestGreen : muted)
                                .padding(.horizontal, 11)
                                .padding(.vertical, 6)
                                .background(selected ? forestGreen.opacity(0.14) : Color.white, in: Capsule())
                                .xiaoyaPointerHover()
                            }
                        }
                    }

                    HStack(spacing: 8) {
                        TextField("选填：一句话夸夸它", text: Binding(
                            get: {
                                guard controller.snapshot.todayHandwriting.bestChars.indices.contains(idx) else { return "" }
                                return controller.snapshot.todayHandwriting.bestChars[idx].reason
                            },
                            set: {
                                guard controller.snapshot.todayHandwriting.bestChars.indices.contains(idx) else { return }
                                controller.snapshot.todayHandwriting.bestChars[idx].reason = $0
                                controller.persistSnapshot()
                            }
                        ))
                        .textFieldStyle(.roundedBorder)

                        Button(controller.isRecordingVoiceNote && controller.activeVoiceTarget == "best-\(idx)" ? "停止录音" : "说一句") {
                            controller.toggleVoiceNote(targetId: "best-\(idx)") { text in
                                guard controller.snapshot.todayHandwriting.bestChars.indices.contains(idx) else { return }
                                controller.snapshot.todayHandwriting.bestChars[idx].reason = text
                                controller.persistSnapshot()
                            }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }
                .padding(12)
                .background(Color.black.opacity(0.035), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }

            HStack {
                Button("← 上一步") { controller.handwritingStep = 1 }.buttonStyle(.bordered)
                Spacer()
                if controller.snapshot.todayHandwriting.bestChars.count < 3 {
                    Button("+ 再夸 1 个") { controller.addBestCharSlotIfAllowed() }.buttonStyle(.bordered)
                }
                Button("下一步：挑 1 个改字 →") { controller.handwritingStep = 3 }
                    .buttonStyle(.borderedProminent)
                    .tint(forestGreen)
                    .controlSize(.large)
            }
        }
        .padding(20)
        .background(Color.white.opacity(0.94), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private var handwritingStep3View: some View {
        let fix = controller.snapshot.todayHandwriting.kidFixChar
        let quickPhrases = quickFixPhrases(for: fix.issueDimension)
        return VStack(alignment: .leading, spacing: 14) {
            Text("只挑 1 个字，明天写 3 遍")
                .font(.system(size: 18, weight: .heavy, design: .rounded))
                .foregroundStyle(ink)

            HStack(spacing: 14) {
                TextField("字", text: Binding(
                    get: { controller.snapshot.todayHandwriting.kidFixChar.char },
                    set: { controller.snapshot.todayHandwriting.kidFixChar.char = String($0.prefix(1)); controller.persistSnapshot() }
                ))
                .font(.custom("STKaiti", size: 42).weight(.bold))
                .multilineTextAlignment(.center)
                .frame(width: 72, height: 72)
                .background(Color(red: 1.0, green: 0.99, blue: 0.97), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(coralRed.opacity(0.7), lineWidth: 1.8))

                VStack(alignment: .leading, spacing: 8) {
                    Text("哪一项要变好？").font(.system(size: 13, weight: .bold)).foregroundStyle(muted)
                    HStack(spacing: 6) {
                        ForEach([HandwritingDimension.grid, .spacing, .structure, .mainStroke], id: \.self) { dim in
                            let selected = fix.issueDimension == dim
                            Button(dim.displayName) {
                                controller.snapshot.todayHandwriting.kidFixChar.issueDimension = dim
                                controller.persistSnapshot()
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 13, weight: .bold, design: .rounded))
                            .foregroundStyle(selected ? forestGreen : muted)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(selected ? forestGreen.opacity(0.14) : Color.black.opacity(0.05), in: Capsule())
                            .xiaoyaPointerHover()
                        }
                    }
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("点一下快捷改法（不用慢慢打字）：").font(.system(size: 12.5, weight: .bold)).foregroundStyle(muted)
                HStack(spacing: 6) {
                    ForEach(quickPhrases, id: \.self) { phrase in
                        Button("+ \(phrase)") {
                            controller.snapshot.todayHandwriting.kidFixChar.howToFix = phrase
                            controller.snapshot.todayHandwriting.kidFixChar.tomorrowRule = phrase
                            controller.persistSnapshot()
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .foregroundStyle(Color(red: 0.58, green: 0.32, blue: 0.05))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(warmAmber.opacity(0.14), in: Capsule())
                        .xiaoyaPointerHover()
                    }
                }
            }

            HStack(spacing: 8) {
                TextField("写成什么样就得分？", text: Binding(
                    get: { controller.snapshot.todayHandwriting.kidFixChar.howToFix },
                    set: { controller.snapshot.todayHandwriting.kidFixChar.howToFix = $0; controller.persistSnapshot() }
                ))
                .textFieldStyle(.roundedBorder)

                Button(controller.isRecordingVoiceNote && controller.activeVoiceTarget == "fix-how" ? "停止录音" : "说一句") {
                    controller.toggleVoiceNote(targetId: "fix-how") { text in
                        controller.snapshot.todayHandwriting.kidFixChar.howToFix = text
                        controller.snapshot.todayHandwriting.kidFixChar.tomorrowRule = text
                        controller.persistSnapshot()
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            TextField("明天只改这一条", text: Binding(
                get: { controller.snapshot.todayHandwriting.kidFixChar.tomorrowRule },
                set: { controller.snapshot.todayHandwriting.kidFixChar.tomorrowRule = $0; controller.persistSnapshot() }
            ))
            .textFieldStyle(.roundedBorder)

            HStack {
                Button("← 上一步") { controller.handwritingStep = 2 }.buttonStyle(.bordered)
                Spacer()
                Button("交卷！发给爸爸妈妈") {
                    controller.submitHandwritingSelfCheck()
                }
                .buttonStyle(.borderedProminent)
                .tint(forestGreen)
                .controlSize(.large)
                .xiaoyaPointerHover()
            }
            .padding(.top, 4)
        }
        .padding(20)
        .background(Color.white.opacity(0.94), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(warmAmber.opacity(0.32), lineWidth: 1.5))
    }

    // MARK: - Small UI Helpers

    private func sproutBadge(done: Int, total: Int) -> some View {
        let icon: String = {
            if done >= total { return "sun.max.fill" }
            if done >= 2 { return "leaf.fill" }
            if done == 1 { return "leaf" }
            return "sparkles"
        }()
        return ZStack {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(forestGreen.opacity(0.14))
                .frame(width: 58, height: 58)
            Image(systemName: icon)
                .font(.system(size: 26, weight: .bold))
                .foregroundStyle(done >= total ? warmAmber : forestGreen)
        }
    }

    private func pillTag(_ text: String, tint: Color) -> some View {
        Text(text)
            .font(.system(size: 11.5, weight: .bold, design: .rounded))
            .foregroundStyle(tint)
            .padding(.horizontal, 9)
            .padding(.vertical, 3)
            .background(tint.opacity(0.12), in: Capsule())
    }

    private func stepChip(index: Int, title: String) -> some View {
        let active = controller.handwritingStep == index
        let done = controller.handwritingStep > index
        return Text(title)
            .font(.system(size: 13, weight: .bold, design: .rounded))
            .foregroundStyle(active ? .white : (done ? forestGreen : muted))
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .background(active ? forestGreen : (done ? forestGreen.opacity(0.14) : Color.black.opacity(0.06)), in: Capsule())
    }

    private func scoreTint(_ val: Int) -> Color {
        if val <= 2 { return coralRed }
        if val == 3 { return warmAmber }
        return forestGreen
    }

    private func label(for tag: HomeworkTypeTag) -> String {
        switch tag {
        case .copy: return "抄写字词"
        case .exam: return "卷子"
        case .workbook: return "练习册"
        }
    }

    private func kidHint(for dim: HandwritingDimension) -> String {
        switch dim {
        case .grid: return "上留空、下贴线，不飞出格子"
        case .spacing: return "字和字中间空半个字，不粘一起"
        case .structure: return "左窄右宽、上紧下松，不歪倒"
        case .mainStroke: return "最长的那一横或撇捺写舒展"
        case .neatness: return "没涂改，写错只划一条线"
        }
    }

    private func checkLabels(for dim: HandwritingDimension) -> [String] {
        switch dim {
        case .grid: return ["上面留空", "下面贴线，不出格", "左右不撞线", "字占格 2/3 以上"]
        case .spacing: return ["字与字空半个字", "一排字底部对齐", "没有粘连", "大小一致"]
        case .structure: return ["左窄右宽（左占 1/3）", "上紧下松", "重心压竖中线", "部件不散"]
        case .mainStroke: return ["长横写足", "撇捺舒展", "竖是直的", "钩/斜钩拉出去"]
        case .neatness: return ["没有涂改（或错了只划一条线）", "没有涂黑/圈掉", "没有用修正带涂花", "没有擦破重描"]
        }
    }

    private func quickFixPhrases(for dim: HandwritingDimension) -> [String] {
        switch dim {
        case .grid: return ["下面贴底线，不出格", "字占格 2/3 以上", "上面留出一点空"]
        case .spacing: return ["字和字中间空半个字", "一排字底部对齐", "笔画不粘连"]
        case .structure: return ["左偏旁收窄到 1/3", "重心压竖中线", "上紧下松不头重"]
        case .mainStroke, .neatness: return ["长横/底横拉长一截", "撇和捺舒展写开", "中间一竖写直"]
        }
    }
}

private struct TianzigeBadge: View {
    let char: String
    let size: CGFloat

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.16, style: .continuous)
                .fill(Color(red: 1.0, green: 0.992, blue: 0.97))
            Canvas { ctx, s in
                let guide = Path { p in
                    p.move(to: CGPoint(x: 2, y: s.height * 0.5))
                    p.addLine(to: CGPoint(x: s.width - 2, y: s.height * 0.5))
                    p.move(to: CGPoint(x: s.width * 0.5, y: 2))
                    p.addLine(to: CGPoint(x: s.width * 0.5, y: s.height - 2))
                }
                ctx.stroke(guide, with: .color(Color(red: 0.85, green: 0.40, blue: 0.32).opacity(0.42)), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
            }
            Text(char)
                .font(.custom("STKaiti", size: size * 0.65).weight(.bold))
                .foregroundStyle(Color(red: 0.12, green: 0.15, blue: 0.13))
        }
        .frame(width: size, height: size)
        .overlay(
            RoundedRectangle(cornerRadius: size * 0.16, style: .continuous)
                .stroke(Color(red: 0.85, green: 0.40, blue: 0.32), lineWidth: 1.8)
        )
    }
}

/// Reuses `HanziWritingMatView`, `HanziStepGridView`, and `HanziRenderedGlyph` directly from NativeHanziHelperView!
private struct ChineseStudyStrokeSheet: View {
    let wordText: String
    let onClose: () -> Void

    @State private var selectedCharIdx = 0
    @State private var step = 0
    @State private var progress: CGFloat = 1

    private var chars: [HanziCharData] {
        HanziQueryEngine.lookup(rawQuery: wordText).chars
    }

    private var activeChar: HanziCharData? {
        guard chars.indices.contains(selectedCharIdx) else { return nil }
        return chars[selectedCharIdx]
    }

    var body: some View {
        VStack(spacing: 14) {
            HStack {
                Text("怎么写「\(wordText)」")
                    .font(.system(size: 17, weight: .heavy, design: .rounded))
                Spacer()
                if chars.count > 1 {
                    HStack(spacing: 6) {
                        ForEach(chars.indices, id: \.self) { idx in
                            Button(chars[idx].char) {
                                selectedCharIdx = idx
                                step = 0
                            }
                            .buttonStyle(.bordered)
                            .tint(selectedCharIdx == idx ? Color(red: 0.122, green: 0.478, blue: 0.361) : .secondary)
                        }
                    }
                }
                Button("我记住啦") { onClose() }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.cancelAction)
            }

            if let data = activeChar {
                let glyph = HanziRenderedGlyph(data)
                HStack(alignment: .top, spacing: 16) {
                    VStack(spacing: 10) {
                        HanziWritingMatView(glyph: glyph, step: step, progress: progress)
                            .frame(width: 220, height: 220)
                        Text("\(data.pinyin) · \(data.metadataSummary)")
                            .font(.system(size: 13.5, weight: .bold, design: .rounded))
                            .foregroundStyle(.secondary)
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        if !data.tip.isEmpty {
                            Text(data.tip)
                                .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                        }
                        HanziStepGridView(glyph: glyph, active: step) { idx in
                            step = idx
                            progress = 1
                        }
                        .frame(minHeight: 190)
                    }
                }
            } else {
                Text("离线笔顺库中未找到「\(wordText)」的矢量数据")
                    .foregroundStyle(.secondary)
                    .padding(30)
            }
        }
        .padding(20)
        .frame(width: 620, height: 340)
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
