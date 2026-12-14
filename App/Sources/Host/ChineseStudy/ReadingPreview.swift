#if DEBUG
import AppKit
import PDFKit
import SwiftUI
import XiaoyaPlatform

/// A disposable reading session. The local launcher supplies one assignment and its PDF
/// over stdin. Neither the regular desktop nor its device binding is started.
@MainActor
final class ReadingPreviewDelegate: NSObject, NSApplicationDelegate {
    private var window: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        Task {
            do {
                let preview = try await ReadingPreview.connect()
                let window = preview.makeWindow()
                self.window = window
                window.center()
                window.makeKeyAndOrderFront(nil)
                NSApp.activate(ignoringOtherApps: true)
            } catch {
                FileHandle.standardError.write(Data("本地试读启动失败，请核对书本、页码和临时后台。\n".utf8))
                exit(1)
            }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

@MainActor @Observable
final class ReadingPreview {
    private struct Configuration: Decodable {
        let port: UInt16
        let password: String
        let bookID: String
        let chapterID: String
        let path: String
        let pages: [Page]
    }

    struct Page: Decodable, Equatable {
        let printed: Int
        let pdf: Int
    }

    let controller: ChineseStudyController
    let document: PDFDocument
    let pages: [Page]
    let accent = Color(red: 0.08, green: 0.45, blue: 0.35)
    private let bookID: String
    private let assignmentID: String
    var currentPage: Page?

    private init(controller: ChineseStudyController, document: PDFDocument,
                 pages: [Page], bookID: String, assignmentID: String) {
        self.controller = controller
        self.document = document
        self.pages = pages
        self.bookID = bookID
        self.assignmentID = assignmentID
    }

    static func connect() async throws -> ReadingPreview {
        guard let line = readLine() else { throw PlatformPairingError.invalidResponse }
        let config = try JSONDecoder().decode(Configuration.self, from: Data(line.utf8))
        guard config.path.hasPrefix("/"), !config.pages.isEmpty,
              let pdf = PDFDocument(url: URL(fileURLWithPath: config.path)), !pdf.isLocked,
              config.pages.allSatisfy({ $0.printed > 0 && $0.pdf > 0 && $0.pdf <= pdf.pageCount }),
              Set(config.pages.map(\.printed)).count == config.pages.count,
              Set(config.pages.map(\.pdf)).count == config.pages.count
        else { throw PlatformPairingError.invalidResponse }
        let pairing = PlatformPairingClient.localPreview(port: config.port)
        _ = try await pairing.login(address: "http://127.0.0.1:\(config.port)", username: "parent",
                                    password: config.password, deviceName: "本地试读",
                                    launcherVersion: "debug", allowsLocalHTTP: true)
        let controller = ChineseStudyController(pairing: pairing)
        controller.openQuickTodayReading()
        await controller.refreshReadingToday()
        guard let day = controller.readingToday, let assignmentID = day.submissionID,
              day.book?.id == config.bookID, let chapter = day.chapter, chapter.id == config.chapterID,
              !chapter.excerpt.isEmpty else { throw PlatformPairingError.invalidResponse }
        return ReadingPreview(controller: controller, document: pdf, pages: config.pages,
                              bookID: config.bookID, assignmentID: assignmentID)
    }

    func matches(_ day: PlatformReadingTodayResponse) -> Bool {
        day.book?.id == bookID && day.submissionID == assignmentID
    }

    func makeWindow() -> NSWindow {
        let available = NSScreen.main?.visibleFrame.size ?? CGSize(width: 1080, height: 830)
        let size = CGSize(width: min(1040, available.width - 30), height: min(820, available.height - 56))
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size),
                              styleMask: [.titled, .closable, .resizable, .miniaturizable],
                              backing: .buffered, defer: false)
        window.title = "小芽伴读 · DEV 隔离试读"
        window.contentMinSize = CGSize(width: 800, height: 560)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: ReadingPreviewView(preview: self, controller: controller))
        window.setContentSize(size)
        return window
    }
}

private struct ReadingPreviewView: View {
    let preview: ReadingPreview
    @ObservedObject var controller: ChineseStudyController
    @State private var enlarged = false

    var body: some View {
        Group {
            if let day = controller.activeReadingQuiz {
                NativeReadingQuizView(controller: controller, day: day, accent: preview.accent, isFullscreen: true)
                .id(day.submissionID)
            } else {
                reading
            }
        }
        .background(XiaoyaPalette.warmPaper)
        .preferredColorScheme(.light)
    }

    private var reading: some View {
        XiaoyaOverlayShell(title: "伴读阅读", subtitle: "DEV 隔离试读 · 退出后清空",
                           symbol: "book", accent: preview.accent, isFullscreen: true,
                           closeHelp: "结束试读", onClose: { NSApp.terminate(nil) }) {
            if let day = controller.readingToday, let chapter = day.chapter, controller.readingLibraryRoute == nil {
                Text("第 \(chapter.chapterNo) 天 · \(XiaoyaTextSanitizer.clean(chapter.title))")
                    .font(XiaoyaType.rounded(XiaoyaType.cardTitle, weight: .bold))
                    .foregroundStyle(XiaoyaPalette.ink)
            }
        } trailing: {
            if preview.currentPage == nil && (controller.readingSubmitted || !controller.readingQuiz.selections.isEmpty) {
                Button(controller.readingSubmitted ? "查看全部解析" : "继续答题", action: controller.openReadingQuiz)
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: preview.accent, compact: true))
                    .xiaoyaPointerHover()
            }
        } content: {
            ZStack {
                Group {
                    if let day = controller.readingToday,
                       preview.matches(day), let book = day.book, let chapter = day.chapter {
                        article(book: book, chapter: chapter)
                    } else {
                        NativeChineseReadingStageView(controller: controller, accent: preview.accent)
                    }
                }
                .disabled(preview.currentPage != nil)
                .accessibilityHidden(preview.currentPage != nil)
                if let page = preview.currentPage {
                    original(page)
                        .background(XiaoyaPalette.stagePaper)
                }
            }
        }
    }

    private func article(book: PlatformReadingBookInfo, chapter: PlatformReadingChapter) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack {
                    Text(XiaoyaTextSanitizer.clean(book.title))
                        .font(XiaoyaType.rounded(XiaoyaType.pageTitle, weight: .bold))
                    Spacer()
                    Button {
                        withAnimation(XiaoyaMotion.panel) { preview.currentPage = preview.pages.first }
                    } label: {
                        Label("看原书 · \(XiaoyaTextSanitizer.clean(chapter.pageRange))", systemImage: "book")
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: preview.accent, compact: true))
                    .xiaoyaPointerHover()
                    .accessibilityIdentifier("original")
                }
                Text(XiaoyaTextSanitizer.clean(chapter.summary))
                    .font(XiaoyaType.rounded(XiaoyaType.sectionTitle, weight: .medium))
                    .foregroundStyle(preview.accent)
                    .lineSpacing(6)
                Divider()
                Text(XiaoyaTextSanitizer.clean(chapter.excerpt))
                    .font(XiaoyaType.kaiti(XiaoyaType.hanzi))
                    .lineSpacing(12)
                    .fixedSize(horizontal: false, vertical: true)
                Divider()
                let buttonTitle = controller.readingSubmitted ? "查看全部解析"
                    : (controller.readingQuiz.selections.isEmpty ? "读完了，去答题" : "继续答题")
                Button(action: controller.openReadingQuiz) {
                    Label(buttonTitle, systemImage: "arrow.right.circle")
                }
                .buttonStyle(XiaoyaPrimaryButtonStyle(accent: preview.accent))
                .xiaoyaPointerHover()
                .accessibilityIdentifier("begin-quiz")
                .frame(maxWidth: .infinity)
            }
            .foregroundStyle(XiaoyaPalette.ink)
            .frame(maxWidth: 796, alignment: .leading)
            .padding(28)
            .background(XiaoyaPalette.warmPaper, in: RoundedRectangle(cornerRadius: 20))
            .frame(maxWidth: .infinity)
        }
    }

    private func original(_ page: ReadingPreview.Page) -> some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                Button {
                    withAnimation(XiaoyaMotion.panel) {
                        preview.currentPage = nil
                        enlarged = false
                    }
                } label: {
                    Label("返回正文", systemImage: "chevron.left")
                }
                .keyboardShortcut(.cancelAction)
                .xiaoyaPointerHover()
                .accessibilityIdentifier("return")
                Spacer()
                Text("书页 \(page.printed) · PDF 第 \(page.pdf) 页")
                    .font(XiaoyaType.rounded(XiaoyaType.sectionTitle, weight: .semibold))
                    .foregroundStyle(XiaoyaPalette.ink)
                Spacer()
                Button(enlarged ? "显示整页" : "放大") { withAnimation(XiaoyaMotion.micro) { enlarged.toggle() } }
                    .xiaoyaPointerHover()
                    .accessibilityIdentifier("zoom")
                if let index = preview.pages.firstIndex(of: page) {
                    ForEach([-1, 1], id: \.self) { delta in
                        let target = index + delta
                        let enabled = preview.pages.indices.contains(target)
                        Button(delta == -1 ? "上一页" : "下一页") {
                            if enabled { preview.currentPage = preview.pages[target] }
                        }
                        .disabled(!enabled)
                        .xiaoyaPointerHover(enabled: enabled)
                        .accessibilityIdentifier(delta == -1 ? "previous" : "next")
                    }
                }
            }
            .buttonStyle(XiaoyaSecondaryButtonStyle(accent: preview.accent, compact: true))
            if let source = preview.document.page(at: page.pdf - 1) {
                let image = Image(nsImage: source.thumbnail(of: CGSize(width: 1750, height: 2450), for: .trimBox))
                    .resizable().scaledToFit().accessibilityLabel("原书第 \(page.printed) 页")
                if enlarged {
                    ScrollView { image.frame(maxWidth: .infinity) }.id(page.pdf)
                } else {
                    image.frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            } else {
                Text("这一页暂时打不开，请返回继续阅读。").font(XiaoyaType.rounded(XiaoyaType.body))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
#endif
