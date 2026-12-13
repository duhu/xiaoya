import AVFoundation
import AVKit
import SwiftUI
import XiaoyaCore
import XiaoyaPlatform

private struct ReadingObserverRemovalBox: @unchecked Sendable {
    let player: AVPlayer
    let token: Any
}

@MainActor
final class ChineseReadingMediaPlayerModel: ObservableObject {
    @Published var player: AVPlayer? = nil
    @Published var activeURL: URL? = nil
    @Published var isPlaying: Bool = false
    @Published var currentTime: Double = 0
    @Published var duration: Double = 0
    @Published var playbackRate: Float = 1.0
    @Published var errorMessage: String? = nil

    private nonisolated(unsafe) var timeObserverToken: Any? = nil
    private nonisolated(unsafe) var timeObserverPlayer: AVPlayer? = nil
    private nonisolated(unsafe) var endObserver: NSObjectProtocol? = nil
    private nonisolated(unsafe) var failedToEndObserver: NSObjectProtocol? = nil
    private nonisolated(unsafe) var itemStatusObservation: NSKeyValueObservation? = nil

    deinit {
        itemStatusObservation?.invalidate()
        itemStatusObservation = nil
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
        }
        endObserver = nil
        if let failedToEndObserver {
            NotificationCenter.default.removeObserver(failedToEndObserver)
        }
        failedToEndObserver = nil
        if let token = timeObserverToken, let observedPlayer = timeObserverPlayer {
            let box = ReadingObserverRemovalBox(player: observedPlayer, token: token)
            if Thread.isMainThread {
                box.player.removeTimeObserver(box.token)
            } else {
                DispatchQueue.main.async {
                    box.player.removeTimeObserver(box.token)
                }
            }
        }
        timeObserverToken = nil
        timeObserverPlayer = nil
    }

    func loadIfNeeded(url: URL) {
        if activeURL == url, player != nil, errorMessage == nil { return }
        stopAndRelease()
        let item = AVPlayerItem(url: url)
        let newPlayer = AVPlayer(playerItem: item)
        self.player = newPlayer
        self.activeURL = url
        self.currentTime = 0
        self.duration = 0
        self.isPlaying = false
        self.errorMessage = nil

        let interval = CMTime(seconds: 0.5, preferredTimescale: 600)
        timeObserverPlayer = newPlayer
        timeObserverToken = Self.addPeriodicTimeObserver(player: newPlayer, interval: interval) { [weak self] seconds in
            Task { @MainActor [weak self] in
                guard let self, let player = self.player, self.activeURL == url else { return }
                if seconds.isFinite && seconds >= 0 {
                    self.currentTime = seconds
                }
                if let dur = player.currentItem?.duration.seconds, dur.isFinite && dur > 0 {
                    self.duration = dur
                }
                self.isPlaying = player.timeControlStatus != .paused
            }
        }

        itemStatusObservation = Self.observeItemStatus(item: item) { [weak self] status, errDesc, durSeconds in
            Task { @MainActor [weak self] in
                guard let self, self.activeURL == url else { return }
                switch status {
                case .failed:
                    self.isPlaying = false
                    let detail = (errDesc ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    self.errorMessage = detail.isEmpty
                        ? "音视频加载失败，请检查网络或稍后重试"
                        : "音视频加载失败：\(detail)"
                case .readyToPlay:
                    self.errorMessage = nil
                    if durSeconds.isFinite && durSeconds > 0 {
                        self.duration = durSeconds
                    }
                case .unknown:
                    break
                @unknown default:
                    break
                }
            }
        }

        endObserver = Self.addItemObserver(
            name: .AVPlayerItemDidPlayToEndTime,
            item: item
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.activeURL == url else { return }
                self.isPlaying = false
            }
        }

        failedToEndObserver = Self.addItemObserver(
            name: .AVPlayerItemFailedToPlayToEndTime,
            item: item
        ) { [weak self] errDesc in
            Task { @MainActor [weak self] in
                guard let self, self.activeURL == url else { return }
                self.isPlaying = false
                let detail = (errDesc ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                self.errorMessage = detail.isEmpty
                    ? "音视频播放中断，请稍后重试"
                    : "音视频播放中断：\(detail)"
            }
        }
    }

    func togglePlayPause() {
        guard let player else { return }
        if player.timeControlStatus != .paused {
            player.pause()
            isPlaying = false
        } else {
            errorMessage = nil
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
        if let player, player.timeControlStatus != .paused {
            player.rate = rate
        }
    }

    func stopAndRelease() {
        itemStatusObservation?.invalidate()
        itemStatusObservation = nil
        if let observedPlayer = timeObserverPlayer, let token = timeObserverToken {
            observedPlayer.removeTimeObserver(token)
        }
        timeObserverToken = nil
        timeObserverPlayer = nil
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
        }
        endObserver = nil
        if let failedToEndObserver {
            NotificationCenter.default.removeObserver(failedToEndObserver)
        }
        failedToEndObserver = nil
        player?.pause()
        player?.replaceCurrentItem(with: nil)
        player = nil
        activeURL = nil
        isPlaying = false
        currentTime = 0
        duration = 0
        errorMessage = nil
    }

    private nonisolated static func addPeriodicTimeObserver(
        player: AVPlayer,
        interval: CMTime,
        onTick: @escaping @Sendable (Double) -> Void
    ) -> Any {
        player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { time in
            onTick(time.seconds)
        }
    }

    private nonisolated static func observeItemStatus(
        item: AVPlayerItem,
        onChange: @escaping @Sendable (AVPlayerItem.Status, String?, Double) -> Void
    ) -> NSKeyValueObservation {
        item.observe(\.status, options: [.initial, .new]) { observedItem, _ in
            let status = observedItem.status
            let errDesc = observedItem.error?.localizedDescription
            let dur = observedItem.duration.seconds
            onChange(status, errDesc, dur)
        }
    }

    private nonisolated static func addItemObserver(
        name: Notification.Name,
        item: AVPlayerItem,
        onEvent: @escaping @Sendable (String?) -> Void
    ) -> NSObjectProtocol {
        NotificationCenter.default.addObserver(
            forName: name,
            object: item,
            queue: .main
        ) { note in
            let errDesc = (note.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error)?.localizedDescription
            onEvent(errDesc)
        }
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

    private func cleanText(_ raw: String) -> String {
        XiaoyaTextSanitizer.clean(raw)
    }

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
                    if !cleanText(chapter.summary).isEmpty || !cleanText(chapter.excerpt).isEmpty {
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
        .onChange(of: controller.readingToday?.submissionID) { _, _ in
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
            Text(cleanText(message))
                .font(.system(size: 14, weight: .medium, design: .rounded))
                .foregroundStyle(muted)
                .multilineTextAlignment(.center)
            Button("重新加载") {
                Task { await controller.refreshReadingToday() }
            }
            .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent))
            .xiaoyaPointerHover()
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
        let gradeTermText = cleanText(book.gradeTerm)
        let bookTitleText = cleanText(book.title)
        let chapterTitleText = cleanText(chapter.title)
        let authorText = cleanText(book.author)
        let pageRangeText = cleanText(chapter.pageRange)

        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        Label("纸质书伴读", systemImage: "book.fill")
                            .font(.system(size: 13, weight: .bold, design: .rounded))
                            .foregroundStyle(accent)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(accent.opacity(0.12), in: Capsule())

                        if !gradeTermText.isEmpty {
                            Text(gradeTermText)
                                .font(.system(size: 13, weight: .semibold, design: .rounded))
                                .foregroundStyle(muted)
                        }

                        if today.status == "completed" {
                            Label("今日已完成", systemImage: "checkmark.seal.fill")
                                .font(.system(size: 13, weight: .bold, design: .rounded))
                                .foregroundStyle(accent)
                        }
                    }

                    Text("《\(bookTitleText)》\(chapterTitleText)")
                        .font(.system(size: 24, weight: .black, design: .rounded))
                        .foregroundStyle(ink)

                    if !authorText.isEmpty {
                        Text(authorText)
                            .font(.system(size: 14, weight: .medium, design: .rounded))
                            .foregroundStyle(muted)
                    }
                }

                Spacer()

                VStack(alignment: .trailing, spacing: 6) {
                    if !pageRangeText.isEmpty {
                        HStack(spacing: 5) {
                            Image(systemName: "doc.text")
                                .font(.system(size: 14, weight: .bold))
                            Text("翻到纸书 \(pageRangeText)")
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
                let rawFilename = chapter.audio.filename ?? "伴读音频"
                let displayFilename = cleanText(rawFilename).isEmpty ? "伴读音频" : cleanText(rawFilename)
                audioPlayerBar(url: url, filename: displayFilename)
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
                .foregroundStyle(selected ? accent : ink)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(selected ? accent.opacity(0.14) : Color.white.opacity(0.75), in: Capsule())
                .overlay(
                    Capsule().stroke(selected ? accent.opacity(0.35) : Color.black.opacity(0.07), lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
        .xiaoyaPointerHover()
    }

    private func audioPlayerBar(url: URL, filename: String) -> some View {
        let sliderUpperBound = max(1, max(audioPlayer.duration, audioPlayer.currentTime))
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Button {
                    videoPlayer.stopAndRelease()
                    audioPlayer.loadIfNeeded(url: url)
                    audioPlayer.togglePlayPause()
                    controller.readingUsedAudio = true
                } label: {
                    Label(audioPlayer.isPlaying ? "暂停伴读" : "播放伴读音频", systemImage: audioPlayer.isPlaying ? "pause.fill" : "play.fill")
                }
                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, emphasized: true, compact: true))
                .xiaoyaPointerHover()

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
                        .xiaoyaPointerHover()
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
                        get: { min(max(0, audioPlayer.currentTime), sliderUpperBound) },
                        set: { audioPlayer.seek(to: $0) }
                    ),
                    in: 0...sliderUpperBound
                )
                .tint(accent)
                Text(formatTime(audioPlayer.duration))
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(muted)
            }

            if let err = audioPlayer.errorMessage {
                mediaErrorNotice(message: err)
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
                }
                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, emphasized: true, compact: true))
                .xiaoyaPointerHover()
            }

            if let err = videoPlayer.errorMessage {
                HStack(spacing: 10) {
                    mediaErrorNotice(message: err)
                    Spacer()
                    Button("重新加载") {
                        videoPlayer.stopAndRelease()
                        videoPlayer.loadIfNeeded(url: url)
                        videoPlayer.togglePlayPause()
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                    .xiaoyaPointerHover()
                }
            }
        }
    }

    private func mediaErrorNotice(message: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(statusCoral)
            Text(cleanText(message))
                .font(.system(size: 13.5, weight: .medium, design: .rounded))
                .foregroundStyle(statusCoral)
        }
    }

    private func summaryAndExcerptCard(chapter: PlatformReadingChapter) -> some View {
        let summaryText = cleanText(chapter.summary)
        let excerptText = cleanText(chapter.excerpt)

        return VStack(alignment: .leading, spacing: 10) {
            if !summaryText.isEmpty {
                Label("本章导读", systemImage: "sparkles")
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .foregroundStyle(ink)
                Text(summaryText)
                    .font(.system(size: 16, weight: .medium, design: .rounded))
                    .foregroundStyle(ink.opacity(0.9))
                    .lineSpacing(5)
            }
            if !excerptText.isEmpty {
                DisclosureGroup(isExpanded: $showExcerpt) {
                    Text(excerptText)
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
                    let wordDisplay = cleanText(word.text)
                    let pinyinDisplay = cleanText(word.pinyin)
                    Button {
                        selectedWordText = isSelected ? nil : word.text
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(wordDisplay)
                                    .font(.custom("Kaiti SC", size: 22))
                                    .foregroundStyle(ink)
                                Spacer()
                                if word.inWordBank || controller.readingAddedWords.contains(word.text) {
                                    Image(systemName: "checkmark.circle.fill")
                                        .font(.system(size: 14))
                                        .foregroundStyle(accent)
                                }
                            }
                            if !pinyinDisplay.isEmpty {
                                Text(pinyinDisplay)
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
                    .xiaoyaPointerHover()
                }
            }

            if let selected = words.first(where: { $0.text == selectedWordText }) {
                let selectedWordText = cleanText(selected.text)
                let selectedPinyin = cleanText(selected.pinyin)
                let selectedKind = cleanText(selected.kindDisplayName)
                let selectedMeaning = cleanText(selected.meaning)
                let selectedExample = cleanText(selected.example)
                let inBank = selected.inWordBank || controller.readingAddedWords.contains(selected.text)
                let isAdding = controller.readingAddingWords.contains(selected.text)

                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 10) {
                        Text(selectedWordText)
                            .font(.custom("Kaiti SC", size: 24))
                            .foregroundStyle(ink)
                        if !selectedPinyin.isEmpty {
                            Text(selectedPinyin)
                                .font(.system(size: 15, weight: .semibold, design: .rounded))
                                .foregroundStyle(accent)
                        }
                        Text(selectedKind)
                            .font(.system(size: 13, weight: .semibold, design: .rounded))
                            .foregroundStyle(muted)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Color.black.opacity(0.05), in: Capsule())
                        Spacer()
                        Button {
                            controller.inspectingStrokeWord = selectedWordText
                        } label: {
                            Label("看笔顺", systemImage: "pencil.tip")
                        }
                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                        .xiaoyaPointerHover()

                        Button {
                            Task { await controller.addReadingWordToBank(selected) }
                        } label: {
                            Label(
                                inBank ? "已在默写词库" : (isAdding ? "正在加入…" : "加入默写词库"),
                                systemImage: inBank ? "checkmark" : "plus.circle"
                            )
                        }
                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, emphasized: !inBank && !isAdding, compact: true))
                        .xiaoyaPointerHover(enabled: !inBank && !isAdding)
                        .disabled(inBank || isAdding)
                    }
                    if !selectedMeaning.isEmpty {
                        Text("释义：\(selectedMeaning)")
                            .font(.system(size: 15, weight: .medium, design: .rounded))
                            .foregroundStyle(ink)
                    }
                    if !selectedExample.isEmpty {
                        Text("例句：\(selectedExample)")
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
        let isAlreadyCompleted = today.status == "completed" && controller.lastReadingSubmitResponse == nil
        let allAnswered = !chapter.questions.isEmpty && chapter.questions.allSatisfy {
            controller.readingSelectedAnswers[$0.index] != nil
        }

        return VStack(alignment: .leading, spacing: 16) {
            HStack {
                Label("读完巩固小测", systemImage: "checkmark.bubble")
                    .font(.system(size: 17, weight: .bold, design: .rounded))
                    .foregroundStyle(ink)
                Spacer()
                if isAlreadyCompleted {
                    Label("今日已完成", systemImage: "checkmark.seal.fill")
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                        .foregroundStyle(accent)
                } else if !chapter.questions.isEmpty {
                    Text("已答 \(controller.readingSelectedAnswers.count) / \(chapter.questions.count) 题")
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                        .foregroundStyle(accent)
                }
            }

            if isAlreadyCompleted {
                alreadyCompletedSummaryBanner(session: today.session)
            } else if chapter.questions.isEmpty {
                if controller.lastReadingSubmitResponse == nil {
                    Text("这一章读完纸质书后，直接点击下方按钮完成今日阅读打卡。")
                        .font(.system(size: 15, weight: .medium, design: .rounded))
                        .foregroundStyle(muted)
                    Button {
                        Task { await controller.submitReadingSession(for: today) }
                    } label: {
                        Label(
                            controller.isSubmittingReading
                                ? "正在提交打卡…"
                                : (controller.readingSubmitFailed ? "重新提交打卡" : "我读完这章了，完成打卡"),
                            systemImage: "checkmark.seal.fill"
                        )
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent))
                    .xiaoyaPointerHover(enabled: !controller.isSubmittingReading)
                    .disabled(controller.isSubmittingReading)
                }
            } else {
                ForEach(chapter.questions) { q in
                    let selected = controller.readingSelectedAnswers[q.index]
                    let promptText = cleanText(q.prompt)
                    let explanationText = cleanText(q.explanation)
                    let excerptText = cleanText(q.excerpt)
                    let isLocked = selected != nil || today.status == "completed" || controller.lastReadingSubmitResponse != nil

                    VStack(alignment: .leading, spacing: 10) {
                        Text("\(q.index + 1). \(promptText)")
                            .font(.system(size: 20, weight: .bold, design: .rounded))
                            .foregroundStyle(ink)

                        VStack(spacing: 8) {
                            ForEach(Array(q.options.enumerated()), id: \.offset) { optIdx, optText in
                                let isChosen = selected == optIdx
                                let isCorrectOpt = optIdx == q.correctIndex
                                let optionLetter = UnicodeScalar(65 + optIdx).map(String.init) ?? "\(optIdx + 1)"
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
                                        Text(q.isTrueFalse ? (optIdx == 0 ? "对" : "错") : optionLetter)
                                            .font(.system(size: 15, weight: .heavy, design: .rounded))
                                            .foregroundStyle(selected != nil && isCorrectOpt ? accent : ink)
                                            .frame(width: 28, height: 28)
                                            .background(Color.black.opacity(0.05), in: Circle())
                                        Text(cleanText(optText))
                                            .font(.system(size: 17, weight: .semibold, design: .rounded))
                                            .foregroundStyle(ink)
                                            .multilineTextAlignment(.leading)
                                        Spacer()
                                        if selected != nil && isCorrectOpt {
                                            Image(systemName: "checkmark.circle.fill")
                                                .font(.system(size: 16))
                                                .foregroundStyle(accent)
                                        } else if isChosen {
                                            Image(systemName: "xmark.circle.fill")
                                                .font(.system(size: 16))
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
                                .xiaoyaPointerHover(enabled: !isLocked)
                                .disabled(isLocked)
                            }
                        }

                        if selected != nil {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(selected == q.correctIndex ? "答对了，读得很仔细！" : "没关系，我们再看看原文怎么写的：")
                                    .font(.system(size: 14, weight: .bold, design: .rounded))
                                    .foregroundStyle(selected == q.correctIndex ? accent : statusAmber)
                                if !explanationText.isEmpty {
                                    Text(explanationText)
                                        .font(.system(size: 15, weight: .medium, design: .rounded))
                                        .foregroundStyle(ink.opacity(0.9))
                                }
                                if !excerptText.isEmpty {
                                    Text("原文依据：\(excerptText)")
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

                if allAnswered && today.status != "completed" && controller.lastReadingSubmitResponse == nil {
                    Button {
                        Task { await controller.submitReadingSession(for: today) }
                    } label: {
                        Label(
                            controller.isSubmittingReading
                                ? "正在提交打卡…"
                                : (controller.readingSubmitFailed ? "重新提交打卡" : "完成今日阅读打卡"),
                            systemImage: "checkmark.seal.fill"
                        )
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent))
                    .xiaoyaPointerHover(enabled: !controller.isSubmittingReading)
                    .disabled(controller.isSubmittingReading)
                }
            }

            if let resp = controller.lastReadingSubmitResponse {
                HStack(spacing: 10) {
                    Image(systemName: "checkmark.seal.fill")
                        .font(.system(size: 18))
                        .foregroundStyle(accent)
                    Text(
                        resp.session.totalQuestions > 0
                            ? "已完成今日阅读（答对 \(resp.session.correctCount)/\(resp.session.totalQuestions) 题），作业本已自动打勾。"
                            : "已完成今日阅读打卡，作业本已自动打勾。"
                    )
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

    private func alreadyCompletedSummaryBanner(session: PlatformReadingSessionSummary?) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: "checkmark.seal.fill")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(accent)
                Text("今日阅读打卡已完成")
                    .font(.system(size: 17, weight: .bold, design: .rounded))
                    .foregroundStyle(ink)
            }

            if let session {
                if session.totalQuestions > 0 {
                    Text("巩固小测答对 \(session.correctCount) / \(session.totalQuestions) 题，作业本已自动打勾。")
                        .font(.system(size: 15, weight: .medium, design: .rounded))
                        .foregroundStyle(ink.opacity(0.9))
                } else {
                    Text("已完成本章纸质书伴读，作业本已自动打勾。")
                        .font(.system(size: 15, weight: .medium, design: .rounded))
                        .foregroundStyle(ink.opacity(0.9))
                }
                if session.durationSeconds > 0 {
                    Text("本次伴读用时 \(formatDurationSummary(session.durationSeconds))，随时可重听伴读音频或复习生字词。")
                        .font(.system(size: 14, weight: .medium, design: .rounded))
                        .foregroundStyle(muted)
                }
            } else {
                Text("已完成本章纸质书伴读，作业本已自动打勾，随时可重听伴读音频或复习生字词。")
                    .font(.system(size: 15, weight: .medium, design: .rounded))
                    .foregroundStyle(ink.opacity(0.9))
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(accent.opacity(0.24), lineWidth: 1)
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
                let dayText = cleanText(item.scheduledDay)
                let bookText = cleanText(item.bookTitle)
                let chapterText = cleanText(item.chapterTitle)
                let pageText = cleanText(item.pageRange)
                HStack {
                    Text(dayText)
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(accent)
                    Text("《\(bookText)》\(chapterText)")
                        .font(.system(size: 14, weight: .medium, design: .rounded))
                        .foregroundStyle(ink)
                    Spacer()
                    if !pageText.isEmpty {
                        Text(pageText)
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

    private func formatDurationSummary(_ seconds: Int) -> String {
        let mins = seconds / 60
        let secs = seconds % 60
        if mins <= 0 {
            return "\(secs) 秒"
        }
        if secs == 0 {
            return "\(mins) 分钟"
        }
        return "\(mins) 分 \(secs) 秒"
    }
}
