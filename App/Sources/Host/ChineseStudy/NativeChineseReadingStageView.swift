import AVFoundation
import AVKit
import SwiftUI
import XiaoyaCore
import XiaoyaPlatform

@MainActor
final class ChineseReadingMediaPlayerModel: ObservableObject {
    @Published var player: AVPlayer? = nil
    @Published var activeURL: URL? = nil
    @Published var isPlaying: Bool = false
    @Published var currentTime: Double = 0
    @Published var duration: Double = 0
    @Published var playbackRate: Float = 1.0

    private var timeObserverToken: Any? = nil
    private var endObserver: NSObjectProtocol? = nil

    func loadIfNeeded(url: URL) {
        if activeURL == url, player != nil { return }
        stopAndRelease()
        let item = AVPlayerItem(url: url)
        let newPlayer = AVPlayer(playerItem: item)
        self.player = newPlayer
        self.activeURL = url
        self.currentTime = 0
        self.duration = 0
        self.isPlaying = false

        let interval = CMTime(seconds: 0.5, preferredTimescale: 600)
        timeObserverToken = newPlayer.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            Task { @MainActor [weak self] in
                guard let self, let player = self.player else { return }
                let sec = time.seconds
                if sec.isFinite && sec >= 0 {
                    self.currentTime = sec
                }
                if let dur = player.currentItem?.duration.seconds, dur.isFinite && dur > 0 {
                    self.duration = dur
                }
                self.isPlaying = player.timeControlStatus == .playing
            }
        }
        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.isPlaying = false
            }
        }
    }

    func togglePlayPause() {
        guard let player else { return }
        if player.timeControlStatus == .playing {
            player.pause()
            isPlaying = false
        } else {
            if duration > 0 && currentTime >= duration - 0.5 {
                player.seek(to: .zero)
            }
            player.playImmediately(atRate: playbackRate)
            isPlaying = true
        }
    }

    func seek(to seconds: Double) {
        guard let player, seconds.isFinite else { return }
        let target = CMTime(seconds: max(0, seconds), preferredTimescale: 600)
        player.seek(to: target)
        currentTime = max(0, seconds)
    }

    func setRate(_ rate: Float) {
        playbackRate = rate
        if let player, player.timeControlStatus == .playing {
            player.rate = rate
        }
    }

    func stopAndRelease() {
        if let player, let token = timeObserverToken {
            player.removeTimeObserver(token)
        }
        timeObserverToken = nil
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
        }
        endObserver = nil
        player?.pause()
        player?.replaceCurrentItem(with: nil)
        player = nil
        activeURL = nil
        isPlaying = false
        currentTime = 0
        duration = 0
    }
}

struct NativeChineseReadingStageView: View {
    @ObservedObject var controller: ChineseStudyController
    let accent: Color

    @StateObject private var audioPlayer = ChineseReadingMediaPlayerModel()
    @StateObject private var videoPlayer = ChineseReadingMediaPlayerModel()
    @State private var selectedWordText: String? = nil
    @State private var showExcerpt: Bool = false
    @State private var activeMediaTab: String = "audio"

    private let ink = XiaoyaPalette.ink
    private let muted = XiaoyaPalette.secondaryInk
    private let warmPaper = XiaoyaPalette.warmPaper
    private let statusAmber = XiaoyaPalette.statusAmber
    private let statusCoral = XiaoyaPalette.statusCoral

    private let rates: [Float] = [0.8, 1.0, 1.25, 1.5]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if controller.isLoadingReading && controller.readingToday == nil {
                    loadingCard
                } else if let error = controller.readingError, controller.readingToday == nil {
                    errorCard(message: error)
                } else if let today = controller.readingToday, today.scheduled,
                          let book = today.book, let chapter = today.chapter {
                    headerCard(today: today, book: book, chapter: chapter)
                    if chapter.audio.available || chapter.video.available {
                        mediaCard(chapter: chapter)
                    }
                    if !chapter.summary.isEmpty || !chapter.excerpt.isEmpty {
                        summaryAndExcerptCard(chapter: chapter)
                    }
                    if !chapter.words.isEmpty {
                        wordPreviewCard(words: chapter.words)
                    }
                    quizAndCompletionCard(today: today, chapter: chapter)
                    if !today.upcoming.isEmpty {
                        upcomingCard(items: today.upcoming)
                    }
                } else {
                    emptyScheduledCard(upcoming: controller.readingToday?.upcoming ?? [])
                }
            }
            .padding(.bottom, 16)
        }
        .onAppear {
            if controller.readingToday == nil && !controller.isLoadingReading {
                Task { await controller.refreshReadingToday() }
            }
            syncDefaultMediaTab()
        }
        .onDisappear {
            audioPlayer.stopAndRelease()
            videoPlayer.stopAndRelease()
        }
        .onChange(of: controller.readingMediaStopSignal) { _, _ in
            audioPlayer.stopAndRelease()
            videoPlayer.stopAndRelease()
        }
        .onChange(of: controller.readingToday?.chapter?.id) { _, _ in
            audioPlayer.stopAndRelease()
            videoPlayer.stopAndRelease()
            selectedWordText = nil
            showExcerpt = false
            syncDefaultMediaTab()
        }
    }

    private func syncDefaultMediaTab() {
        guard let ch = controller.readingToday?.chapter else { return }
        if ch.audio.available {
            activeMediaTab = "audio"
        } else if ch.video.available {
            activeMediaTab = "video"
        }
    }

    private var loadingCard: some View {
        VStack(spacing: 14) {
            ProgressView()
            Text("正在加载今日伴读计划…")
                .font(.system(size: 16, weight: .semibold, design: .rounded))
                .foregroundStyle(muted)
        }
        .frame(maxWidth: .infinity)
        .padding(36)
        .background(warmPaper, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private func errorCard(message: String) -> some View {
        VStack(spacing: 14) {
            Image(systemName: "wifi.exclamationmark")
                .font(.system(size: 28, weight: .semibold))
                .foregroundStyle(statusCoral)
            Text("暂时无法读取今日阅读计划")
                .font(.system(size: 18, weight: .bold, design: .rounded))
                .foregroundStyle(ink)
            Text(message)
                .font(.system(size: 14, weight: .medium, design: .rounded))
                .foregroundStyle(muted)
            Button("重新加载") {
                Task { await controller.refreshReadingToday() }
            }
            .buttonStyle(.borderedProminent)
            .tint(accent)
        }
        .frame(maxWidth: .infinity)
        .padding(32)
        .background(warmPaper, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private func headerCard(
        today: PlatformReadingTodayResponse,
        book: PlatformReadingBookInfo,
        chapter: PlatformReadingChapter
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        Label("纸质书伴读", systemImage: "book.fill")
                            .font(.system(size: 13, weight: .bold, design: .rounded))
                            .foregroundStyle(accent)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(accent.opacity(0.12), in: Capsule())

                        if !book.gradeTerm.isEmpty {
                            Text(book.gradeTerm)
                                .font(.system(size: 13, weight: .semibold, design: .rounded))
                                .foregroundStyle(muted)
                        }

                        if today.status == "completed" {
                            Label("今日已完成", systemImage: "checkmark.seal.fill")
                                .font(.system(size: 13, weight: .bold, design: .rounded))
                                .foregroundStyle(accent)
                        }
                    }

                    Text("《\(book.title)》\(chapter.title)")
                        .font(.system(size: 24, weight: .black, design: .rounded))
                        .foregroundStyle(ink)

                    if !book.author.isEmpty {
                        Text(book.author)
                            .font(.system(size: 14, weight: .medium, design: .rounded))
                            .foregroundStyle(muted)
                    }
                }

                Spacer()

                VStack(alignment: .trailing, spacing: 6) {
                    if !chapter.pageRange.isEmpty {
                        HStack(spacing: 5) {
                            Image(systemName: "doc.text")
                                .font(.system(size: 14, weight: .bold))
                            Text("翻到纸书 \(chapter.pageRange)")
                                .font(.system(size: 16, weight: .heavy, design: .rounded))
                        }
                        .foregroundStyle(ink)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(Color.white.opacity(0.85), in: Capsule())
                        .overlay(Capsule().stroke(accent.opacity(0.28), lineWidth: 1))
                    }

                    Text("建议阅读约 \(chapter.estimatedMinutes) 分钟")
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .foregroundStyle(muted)
                }
            }
        }
        .padding(20)
        .background(warmPaper, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(Color.black.opacity(0.06), lineWidth: 1)
        )
    }

    private func mediaCard(chapter: PlatformReadingChapter) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("伴读音视频", systemImage: "headphones")
                    .font(.system(size: 16, weight: .bold, design: .rounded))
                    .foregroundStyle(ink)
                Spacer()
                if chapter.audio.available && chapter.video.available {
                    HStack(spacing: 8) {
                        mediaTabButton(id: "audio", title: "伴读音频", symbol: "waveform")
                        mediaTabButton(id: "video", title: "伴读视频", symbol: "play.rectangle")
                    }
                }
            }

            if activeMediaTab == "audio", chapter.audio.available, let rel = chapter.audio.url,
               let url = controller.resolveReadingMediaURL(rel) {
                audioPlayerBar(url: url, filename: chapter.audio.filename ?? "伴读音频")
            } else if activeMediaTab == "video", chapter.video.available, let rel = chapter.video.url,
                      let url = controller.resolveReadingMediaURL(rel) {
                videoPlayerBox(url: url)
            }
        }
        .padding(18)
        .background(warmPaper, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(Color.black.opacity(0.06), lineWidth: 1)
        )
    }

    private func mediaTabButton(id: String, title: String, symbol: String) -> some View {
        let selected = activeMediaTab == id
        return Button {
            if id == "audio" { videoPlayer.stopAndRelease() } else { audioPlayer.stopAndRelease() }
            activeMediaTab = id
        } label: {
            Label(title, systemImage: symbol)
                .font(.system(size: 14, weight: .bold, design: .rounded))
                .foregroundStyle(selected ? Color.white : ink)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(selected ? accent : Color.white.opacity(0.7), in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private func audioPlayerBar(url: URL, filename: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Button {
                    videoPlayer.stopAndRelease()
                    audioPlayer.loadIfNeeded(url: url)
                    audioPlayer.togglePlayPause()
                    controller.readingUsedAudio = true
                } label: {
                    Label(audioPlayer.isPlaying ? "暂停伴读" : "播放伴读音频", systemImage: audioPlayer.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                        .foregroundStyle(ink)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(Color.white, in: Capsule())
                        .overlay(Capsule().stroke(accent.opacity(0.35), lineWidth: 1))
                }
                .buttonStyle(.plain)

                Text(filename)
                    .font(.system(size: 14, weight: .medium, design: .rounded))
                    .foregroundStyle(muted)
                    .lineLimit(1)

                Spacer()

                HStack(spacing: 6) {
                    ForEach(rates, id: \.self) { rate in
                        let selected = abs(audioPlayer.playbackRate - rate) < 0.01
                        Button("\(rate == 1.0 ? "1.0" : String(format: "%g", rate))x") {
                            audioPlayer.setRate(rate)
                        }
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .foregroundStyle(selected ? accent : muted)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(selected ? accent.opacity(0.14) : Color.white.opacity(0.6), in: Capsule())
                        .buttonStyle(.plain)
                    }
                }
            }

            HStack(spacing: 10) {
                Text(formatTime(audioPlayer.currentTime))
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(muted)
                Slider(
                    value: Binding(
                        get: { audioPlayer.currentTime },
                        set: { audioPlayer.seek(to: $0) }
                    ),
                    in: 0...max(1, audioPlayer.duration)
                )
                .tint(accent)
                Text(formatTime(audioPlayer.duration))
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(muted)
            }
        }
    }

    private func videoPlayerBox(url: URL) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if let player = videoPlayer.player, videoPlayer.activeURL == url {
                VideoPlayer(player: player)
                    .frame(height: 280)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            } else {
                Button {
                    audioPlayer.stopAndRelease()
                    videoPlayer.loadIfNeeded(url: url)
                    videoPlayer.togglePlayPause()
                    controller.readingUsedVideo = true
                } label: {
                    Label("加载并播放伴读视频", systemImage: "play.rectangle.fill")
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                        .foregroundStyle(ink)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(Color.white, in: Capsule())
                        .overlay(Capsule().stroke(accent.opacity(0.35), lineWidth: 1))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func summaryAndExcerptCard(chapter: PlatformReadingChapter) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if !chapter.summary.isEmpty {
                Label("本章导读", systemImage: "sparkles")
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .foregroundStyle(ink)
                Text(chapter.summary)
                    .font(.system(size: 16, weight: .medium, design: .rounded))
                    .foregroundStyle(ink.opacity(0.9))
                    .lineSpacing(5)
            }
            if !chapter.excerpt.isEmpty {
                DisclosureGroup(isExpanded: $showExcerpt) {
                    Text(chapter.excerpt)
                        .font(.system(size: 15, weight: .regular, design: .serif))
                        .foregroundStyle(ink.opacity(0.88))
                        .lineSpacing(6)
                        .padding(.top, 8)
                } label: {
                    Text("展开原文精彩摘录（可选）")
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                        .foregroundStyle(accent)
                }
            }
        }
        .padding(18)
        .background(warmPaper, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(Color.black.opacity(0.06), lineWidth: 1)
        )
    }

    private func wordPreviewCard(words: [PlatformReadingWord]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("生字与好词预习卡（\(words.count) 个）", systemImage: "character.book.closed")
                    .font(.system(size: 16, weight: .bold, design: .rounded))
                    .foregroundStyle(ink)
                Spacer()
                Text("点击词语看释义、笔顺或加入默写词库")
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .foregroundStyle(muted)
            }

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 10)], spacing: 10) {
                ForEach(words) { word in
                    let isSelected = selectedWordText == word.text
                    Button {
                        selectedWordText = isSelected ? nil : word.text
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(word.text)
                                    .font(.custom("Kaiti SC", size: 22))
                                    .foregroundStyle(ink)
                                Spacer()
                                if word.inWordBank || controller.readingAddedWords.contains(word.text) {
                                    Image(systemName: "checkmark.circle.fill")
                                        .font(.system(size: 14))
                                        .foregroundStyle(accent)
                                }
                            }
                            if !word.pinyin.isEmpty {
                                Text(word.pinyin)
                                    .font(.system(size: 13, weight: .medium, design: .rounded))
                                    .foregroundStyle(muted)
                            }
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(isSelected ? accent.opacity(0.12) : Color.white.opacity(0.85), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .stroke(isSelected ? accent : Color.black.opacity(0.07), lineWidth: isSelected ? 1.5 : 1)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }

            if let selected = words.first(where: { $0.text == selectedWordText }) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 10) {
                        Text(selected.text)
                            .font(.custom("Kaiti SC", size: 24))
                            .foregroundStyle(ink)
                        if !selected.pinyin.isEmpty {
                            Text(selected.pinyin)
                                .font(.system(size: 15, weight: .semibold, design: .rounded))
                                .foregroundStyle(accent)
                        }
                        Text(selected.kindDisplayName)
                            .font(.system(size: 13, weight: .semibold, design: .rounded))
                            .foregroundStyle(muted)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Color.black.opacity(0.05), in: Capsule())
                        Spacer()
                        Button {
                            controller.inspectingStrokeWord = selected.text
                        } label: {
                            Label("看笔顺", systemImage: "pencil.tip")
                                .font(.system(size: 14, weight: .bold, design: .rounded))
                        }
                        .buttonStyle(.bordered)

                        let inBank = selected.inWordBank || controller.readingAddedWords.contains(selected.text)
                        Button {
                            Task { await controller.addReadingWordToBank(selected) }
                        } label: {
                            Label(inBank ? "已在默写词库" : "加入默写词库", systemImage: inBank ? "checkmark" : "plus.circle")
                                .font(.system(size: 14, weight: .bold, design: .rounded))
                        }
                        .buttonStyle(.bordered)
                        .disabled(inBank)
                    }
                    if !selected.meaning.isEmpty {
                        Text("释义：\(selected.meaning)")
                            .font(.system(size: 15, weight: .medium, design: .rounded))
                            .foregroundStyle(ink)
                    }
                    if !selected.example.isEmpty {
                        Text("例句：\(selected.example)")
                            .font(.system(size: 14, weight: .regular, design: .rounded))
                            .foregroundStyle(muted)
                    }
                }
                .padding(14)
                .background(Color.white.opacity(0.92), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
        }
        .padding(18)
        .background(warmPaper, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(Color.black.opacity(0.06), lineWidth: 1)
        )
    }

    private func quizAndCompletionCard(
        today: PlatformReadingTodayResponse,
        chapter: PlatformReadingChapter
    ) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Label("读完巩固小测", systemImage: "checkmark.bubble")
                    .font(.system(size: 17, weight: .bold, design: .rounded))
                    .foregroundStyle(ink)
                Spacer()
                if !chapter.questions.isEmpty {
                    Text("已答 \(controller.readingSelectedAnswers.count) / \(chapter.questions.count) 题")
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                        .foregroundStyle(accent)
                }
            }

            if chapter.questions.isEmpty {
                Text("这一章读完纸质书后，直接点击下方按钮完成今日阅读打卡。")
                    .font(.system(size: 15, weight: .medium, design: .rounded))
                    .foregroundStyle(muted)
                Button {
                    Task { await controller.submitReadingSession() }
                } label: {
                    Label(today.status == "completed" ? "已完成今日阅读" : "我读完这章了，完成打卡", systemImage: "checkmark.seal.fill")
                        .font(.system(size: 17, weight: .bold, design: .rounded))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                }
                .buttonStyle(.borderedProminent)
                .tint(accent)
                .disabled(controller.isSubmittingReading || today.status == "completed")
            } else {
                ForEach(chapter.questions) { q in
                    let selected = controller.readingSelectedAnswers[q.index]
                    VStack(alignment: .leading, spacing: 10) {
                        Text("\(q.index + 1). \(q.prompt)")
                            .font(.system(size: 20, weight: .bold, design: .rounded))
                            .foregroundStyle(ink)

                        VStack(spacing: 8) {
                            ForEach(Array(q.options.enumerated()), id: \.offset) { optIdx, optText in
                                let isChosen = selected == optIdx
                                let isCorrectOpt = optIdx == q.correctIndex
                                let bgColor: Color = {
                                    guard selected != nil else { return Color.white.opacity(0.9) }
                                    if isCorrectOpt { return accent.opacity(0.16) }
                                    if isChosen { return statusCoral.opacity(0.16) }
                                    return Color.white.opacity(0.55)
                                }()
                                let borderColor: Color = {
                                    guard selected != nil else { return Color.black.opacity(0.08) }
                                    if isCorrectOpt { return accent }
                                    if isChosen { return statusCoral }
                                    return Color.black.opacity(0.06)
                                }()
                                Button {
                                    controller.selectReadingAnswer(questionIndex: q.index, optionIndex: optIdx)
                                } label: {
                                    HStack(spacing: 10) {
                                        Text(q.isTrueFalse ? (optIdx == 0 ? "对" : "错") : String(UnicodeScalar(65 + optIdx)!))
                                            .font(.system(size: 15, weight: .heavy, design: .rounded))
                                            .foregroundStyle(selected != nil && isCorrectOpt ? accent : ink)
                                            .frame(width: 28, height: 28)
                                            .background(Color.black.opacity(0.05), in: Circle())
                                        Text(optText)
                                            .font(.system(size: 17, weight: .semibold, design: .rounded))
                                            .foregroundStyle(ink)
                                            .multilineTextAlignment(.leading)
                                        Spacer()
                                        if selected != nil && isCorrectOpt {
                                            Image(systemName: "checkmark.circle.fill")
                                                .foregroundStyle(accent)
                                        } else if isChosen {
                                            Image(systemName: "xmark.circle.fill")
                                                .foregroundStyle(statusCoral)
                                        }
                                    }
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 12)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(bgColor, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                                            .stroke(borderColor, lineWidth: 1.2)
                                    )
                                }
                                .buttonStyle(.plain)
                                .disabled(selected != nil)
                            }
                        }

                        if selected != nil {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(selected == q.correctIndex ? "答对了，读得很仔细！" : "没关系，我们再看看原文怎么写的：")
                                    .font(.system(size: 14, weight: .bold, design: .rounded))
                                    .foregroundStyle(selected == q.correctIndex ? accent : statusAmber)
                                if !q.explanation.isEmpty {
                                    Text(q.explanation)
                                        .font(.system(size: 15, weight: .medium, design: .rounded))
                                        .foregroundStyle(ink.opacity(0.9))
                                }
                                if !q.excerpt.isEmpty {
                                    Text("原文依据：\(q.excerpt)")
                                        .font(.system(size: 14, weight: .regular, design: .serif))
                                        .foregroundStyle(muted)
                                }
                            }
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color.white.opacity(0.8), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                    }
                    .padding(14)
                    .background(Color.white.opacity(0.65), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
            }

            if let resp = controller.lastReadingSubmitResponse {
                HStack(spacing: 10) {
                    Image(systemName: "checkmark.seal.fill")
                        .font(.system(size: 18))
                        .foregroundStyle(accent)
                    Text("已完成今日阅读（答对 \(resp.session.correctCount)/\(resp.session.totalQuestions) 题），作业本已自动打勾。")
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                        .foregroundStyle(ink)
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
        }
        .padding(18)
        .background(warmPaper, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(Color.black.opacity(0.06), lineWidth: 1)
        )
    }

    private func emptyScheduledCard(upcoming: [PlatformReadingUpcomingItem]) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("今天还没有安排阅读任务")
                .font(.system(size: 20, weight: .bold, design: .rounded))
                .foregroundStyle(ink)
            Text("家长可以在家长后台「语文 → 阅读书库与计划」中导入书本并安排每日伴读章节。")
                .font(.system(size: 15, weight: .medium, design: .rounded))
                .foregroundStyle(muted)
            if !upcoming.isEmpty {
                upcomingCard(items: upcoming)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(24)
        .background(warmPaper, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private func upcomingCard(items: [PlatformReadingUpcomingItem]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("接下来要读", systemImage: "calendar")
                .font(.system(size: 15, weight: .bold, design: .rounded))
                .foregroundStyle(ink)
            ForEach(items.prefix(3)) { item in
                HStack {
                    Text(item.scheduledDay)
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(accent)
                    Text("《\(item.bookTitle)》\(item.chapterTitle)")
                        .font(.system(size: 14, weight: .medium, design: .rounded))
                        .foregroundStyle(ink)
                    Spacer()
                    if !item.pageRange.isEmpty {
                        Text(item.pageRange)
                            .font(.system(size: 13, weight: .medium, design: .rounded))
                            .foregroundStyle(muted)
                    }
                }
            }
        }
        .padding(16)
        .background(Color.white.opacity(0.75), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func formatTime(_ seconds: Double) -> String {
        guard seconds.isFinite && seconds > 0 else { return "00:00" }
        let total = Int(seconds)
        return String(format: "%02d:%02d", total / 60, total % 60)
    }
}
