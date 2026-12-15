import AVFoundation
import AVKit
import SwiftUI
import XiaoyaCore
import XiaoyaPlatform

private struct ReadingObserverRemovalBox: @unchecked Sendable {
    let player: AVPlayer
    let token: Any
}

/// Native AppKit `AVPlayerView` wrapper avoiding SwiftUI's `_AVKit_SwiftUI.VideoPlayer`
/// cross-import shim (which crashes with `SIGABRT` in `getSuperclassMetadata` when
/// `AVKit.framework` is not explicitly linked or `_AVKit_SwiftUI` resolves `AVPlayerView`).
struct XiaoyaNativeVideoPlayerView: NSViewRepresentable {
    let player: AVPlayer

    func makeNSView(context: Context) -> AVPlayerView {
        let view = AVPlayerView()
        view.controlsStyle = .inline
        // AppKit AVPlayerView's built-in fullscreen button cannot take over from inside
        // SwiftUI overlays; our overlay provides a dedicated 100% full-window theater mode.
        view.showsFullScreenToggleButton = false
        view.allowsPictureInPicturePlayback = false
        view.videoGravity = .resizeAspect
        view.player = player
        return view
    }

    func updateNSView(_ nsView: AVPlayerView, context: Context) {
        if nsView.player !== player {
            nsView.player = player
        }
    }

    static func dismantleNSView(_ nsView: AVPlayerView, coordinator: ()) {
        nsView.player = nil
    }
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

    private var isBrowsing: Bool { controller.readingLibraryRoute != nil }

    private var displayedChapter: PlatformReadingChapter? {
        if case let .chapter(_, chapter) = controller.readingLibraryPage { return chapter }
        return isBrowsing ? nil : controller.readingToday?.chapter
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                XiaoyaSegmentedControl(items: [
                    XiaoyaSegmentItem(id: "today", title: "今日阅读", symbol: "calendar"),
                    XiaoyaSegmentItem(id: "library", title: "家庭书库", symbol: "books.vertical"),
                ], selectedId: isBrowsing ? "library" : "today", accent: accent) { selection in
                    guard (selection == "library") != isBrowsing else { return }
                    controller.showReadingLibrary(selection == "library" ? .books : nil)
                }
                if let route = controller.readingLibraryRoute {
                    Text("自由查阅，完成打卡请回「今日阅读」")
                        .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .medium))
                        .foregroundStyle(muted)
                    Spacer()
                    if let parent = route.parent {
                        Button {
                            controller.showReadingLibrary(parent)
                        } label: {
                            Label(parent == .books ? "返回书架" : "返回目录", systemImage: "chevron.left")
                        }
                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                        .xiaoyaPointerHover()
                    }
                    Button {
                        controller.showReadingLibrary(route)
                    } label: {
                        Label("刷新", systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(XiaoyaGlassPillButtonStyle(accent: accent, compact: true))
                    .xiaoyaPointerHover()
                }
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if isBrowsing {
                        libraryContent
                    } else {
                        todayContent
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.bottom, 16)
            }
            .id(controller.readingLibraryRoute)
        }
        .onAppear {
            if controller.readingToday == nil && !controller.isLoadingReading {
                Task { await controller.refreshReadingToday() }
            }
            resetChapterView()
        }
        .onDisappear { stopPlayers() }
        .onChange(of: controller.readingMediaStopSignal) { _, _ in stopPlayers() }
        .onChange(of: controller.readingLibraryRoute) { _, _ in resetChapterView() }
        .onChange(of: displayedChapter?.id) { _, _ in
            if isBrowsing { resetChapterView() }
        }
        .onChange(of: controller.readingToday?.submissionID) { _, _ in
            if !isBrowsing { resetChapterView() }
        }
    }

    private func stopPlayers() {
        audioPlayer.stopAndRelease()
        videoPlayer.stopAndRelease()
    }

    private func resetChapterView() {
        stopPlayers()
        selectedWordText = nil
        showExcerpt = isBrowsing
        activeMediaTab = displayedChapter?.audio.available == false ? "video" : "audio"
    }

    @ViewBuilder private var todayContent: some View {
        if controller.isLoadingReading && controller.readingToday == nil {
            loadingCard
        } else if let error = controller.readingError, controller.readingToday == nil {
            errorCard(message: error)
        } else if let today = controller.readingToday, today.scheduled,
                  let book = today.book, let chapter = today.chapter {
            chapterContent(book: book, chapter: chapter, completed: controller.readingSubmitted)
            quizAndCompletionCard(today: today, chapter: chapter)
            if !today.upcoming.isEmpty { upcomingCard(items: today.upcoming) }
        } else {
            emptyScheduledCard(upcoming: controller.readingToday?.upcoming ?? [])
        }
    }

    @ViewBuilder private func chapterContent(
        book: PlatformReadingBookInfo, chapter: PlatformReadingChapter, completed: Bool = false
    ) -> some View {
        headerCard(completed: completed, book: book, chapter: chapter)
        if chapter.audio.available || chapter.video.available {
            mediaCard(chapter: chapter)
        }
        if !cleanText(chapter.summary).isEmpty || !cleanText(chapter.excerpt).isEmpty {
            summaryAndExcerptCard(chapter: chapter)
        }
        if !chapter.words.isEmpty { wordPreviewCard(words: chapter.words) }
    }

    @ViewBuilder private var libraryContent: some View {
        if let error = controller.readingLibraryError {
            libraryNote("暂时无法打开书库", detail: cleanText(error))
        } else if let page = controller.readingLibraryPage {
            switch page {
            case .books(let books):
                if books.isEmpty {
                    libraryNote("书架上还没有书", detail: "请家长在后台「学习资源 → 学习资料」添加书本。")
                } else {
                    Text("选一本书")
                        .font(XiaoyaType.rounded(XiaoyaType.cardTitle, weight: .bold))
                        .foregroundStyle(ink)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 280), spacing: 14)], spacing: 14) {
                        ForEach(books) { book in libraryBookTile(book) }
                    }
                }
            case .contents(let book, let chapters):
                Text("《\(cleanText(book.title))》目录")
                    .font(XiaoyaType.rounded(XiaoyaType.pageTitle, weight: .bold))
                    .foregroundStyle(ink)
                if chapters.isEmpty {
                    libraryNote("这本书还没有章节", detail: "请家长在后台「学习资料」里为这本书添加章节。")
                } else {
                    LazyVStack(spacing: 8) {
                        ForEach(chapters) { chapter in
                            libraryChapterRow(book: book, chapter: chapter)
                        }
                    }
                }
            case .chapter(let book, let chapter):
                chapterContent(book: book, chapter: chapter)
                if cleanText(chapter.summary).isEmpty && cleanText(chapter.excerpt).isEmpty &&
                    !chapter.audio.available && !chapter.video.available && chapter.words.isEmpty {
                    libraryNote("翻开纸质书，读一读这一章", detail: "这一章暂时没有配套的导读或音视频。")
                }
            }
        } else {
            ProgressView("正在打开书库…")
                .font(XiaoyaType.rounded(XiaoyaType.body))
                .frame(maxWidth: .infinity)
                .padding(32)
        }
    }

    private func libraryNote(_ title: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(XiaoyaType.rounded(XiaoyaType.cardTitle, weight: .bold)).foregroundStyle(ink)
            Text(detail).font(XiaoyaType.rounded(XiaoyaType.body)).foregroundStyle(muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(22)
        .background(warmPaper, in: RoundedRectangle(cornerRadius: 18))
    }

    private func libraryBookTile(_ book: PlatformReadingBookInfo) -> some View {
        let details = [cleanText(book.author), cleanText(book.gradeTerm)].filter { !$0.isEmpty }
        return Button {
            controller.showReadingLibrary(.contents(bookId: book.id))
        } label: {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Image(systemName: "book.closed")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(accent)
                    Text("\(book.chapterCount ?? 0) 章")
                    Spacer()
                    Image(systemName: "chevron.right")
                }
                .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .semibold))
                .foregroundStyle(muted)
                Text(cleanText(book.title))
                    .font(XiaoyaType.rounded(XiaoyaType.cardTitle, weight: .bold))
                    .foregroundStyle(ink)
                    .lineLimit(2, reservesSpace: true)
                Text(details.joined(separator: " · "))
                    .font(XiaoyaType.rounded(XiaoyaType.subhead))
                    .foregroundStyle(muted)
                    .lineLimit(1, reservesSpace: true)
            }
            .padding(18)
            .background(warmPaper, in: RoundedRectangle(cornerRadius: 16))
        }
        .buttonStyle(XiaoyaInteractiveTileButtonStyle(accent: accent, cornerRadius: 16))
        .xiaoyaPointerHover()
    }

    private func libraryChapterRow(
        book: PlatformReadingBookInfo, chapter: PlatformReadingChapterSummary
    ) -> some View {
        Button {
            controller.showReadingLibrary(.chapter(bookId: book.id, chapterId: chapter.id))
        } label: {
            HStack(spacing: 14) {
                Text("第 \(chapter.chapterNo) 章")
                    .foregroundStyle(accent)
                Text(cleanText(chapter.title))
                    .font(XiaoyaType.rounded(XiaoyaType.sectionTitle, weight: .bold))
                    .foregroundStyle(ink)
                Spacer()
                Text(cleanText(chapter.pageRange))
                if chapter.hasAudio { Image(systemName: "headphones").accessibilityLabel("有音频") }
                if chapter.hasVideo { Image(systemName: "play.rectangle").accessibilityLabel("有视频") }
                Image(systemName: "chevron.right")
            }
            .font(XiaoyaType.rounded(XiaoyaType.body, weight: .medium))
            .foregroundStyle(muted)
            .padding(16)
            .background(warmPaper, in: RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(XiaoyaInteractiveTileButtonStyle(accent: accent, cornerRadius: 14))
        .xiaoyaPointerHover()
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
        completed: Bool,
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

                        if completed {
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
                    if !isBrowsing { controller.readingUsedAudio = true }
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
                XiaoyaNativeVideoPlayerView(player: player)
                    .frame(height: 280)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            } else {
                Button {
                    audioPlayer.stopAndRelease()
                    videoPlayer.loadIfNeeded(url: url)
                    videoPlayer.togglePlayPause()
                    if !isBrowsing { controller.readingUsedVideo = true }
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
                    Text(isBrowsing ? "原文摘录" : "展开原文精彩摘录（可选）")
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
                Text(isBrowsing ? "点击词语看释义和笔顺" : "点击词语看释义、笔顺或加入默写词库")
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
                                if word.inWordBank || (!isBrowsing && controller.readingAddedWords.contains(word.text)) {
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

                        if !isBrowsing {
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
        today: PlatformReadingTodayResponse, chapter: PlatformReadingChapter
    ) -> some View {
        let finished = controller.readingSubmitted
        let count = chapter.questions.count
        let answered = controller.readingQuiz.selections.count
        let busy = controller.isSubmittingReading
        return VStack(alignment: .leading, spacing: 14) {
            if finished {
                alreadyCompletedSummaryBanner(session: today.session)
            } else if count > 0 {
                Label("读完巩固小测 · \(count) 题", systemImage: "checkmark.bubble")
                    .font(XiaoyaType.rounded(XiaoyaType.sectionTitle, weight: .bold))
                    .foregroundStyle(ink)
                Text(answered == 0 ? "一次答一题，可以回看原文。检查交卷后一起看解析。" : "已选 \(answered) / \(count) 题，可以继续作答或修改。")
                    .font(XiaoyaType.rounded(XiaoyaType.body, weight: .medium))
                    .foregroundStyle(muted)
            } else {
                Text("这一章读完纸质书后，点下方按钮完成今日阅读打卡。")
                    .font(XiaoyaType.rounded(XiaoyaType.body, weight: .medium))
                    .foregroundStyle(muted)
            }
            if count > 0 {
                let title = finished ? "查看全部解析" : (answered == 0 ? "读完了，去答题" : "继续答题")
                Button(action: controller.openReadingQuiz) {
                    Label(title, systemImage: finished ? "text.book.closed" : "arrow.right.circle")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent))
                .disabled(busy)
                .xiaoyaPointerHover(enabled: !busy)
                .accessibilityIdentifier("begin-quiz")
            } else if !finished {
                Button {
                    Task { await controller.submitReadingSession(for: today) }
                } label: {
                    Label(busy ? "正在提交打卡…" : (controller.readingSubmitFailed ? "重新提交打卡" : "我读完这章了，完成打卡"),
                          systemImage: "checkmark.seal")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent))
                .disabled(busy)
                .xiaoyaPointerHover(enabled: !busy)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(warmPaper, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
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
            Button {
                controller.showReadingLibrary(.books)
            } label: {
                Label("去家庭书库选书", systemImage: "books.vertical")
            }
            .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent))
            .xiaoyaPointerHover()
            Text("家长可以在后台「学习资源 → 学习资料」添加书本，再到「语文 → 阅读计划与记录」安排每日阅读。")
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
