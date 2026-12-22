import AppKit
import PDFKit
import QuartzCore
import SwiftUI
import XiaoyaPlatform

// MARK: - Native PDF Reading Modes & Navigation Commands

enum LearningPDFDisplayMode: String, CaseIterable, Identifiable {
    case twoUp
    case continuous
    case singlePage

    var id: String { rawValue }

    var label: String {
        switch self {
        case .twoUp: return "双页摊开"
        case .continuous: return "连续滚读"
        case .singlePage: return "单页精读"
        }
    }

    var shortLabel: String {
        switch self {
        case .twoUp: return "双页"
        case .continuous: return "滚读"
        case .singlePage: return "单页"
        }
    }

    var systemImage: String {
        switch self {
        case .twoUp: return "book.pages"
        case .continuous: return "scroll"
        case .singlePage: return "doc.plaintext"
        }
    }

    var pdfDisplayMode: PDFDisplayMode {
        switch self {
        case .twoUp: return .twoUp
        case .continuous: return .singlePageContinuous
        case .singlePage: return .singlePage
        }
    }

    private static let defaultsKey = "xiaoya.learning.pdf.displayMode"
    private static let warmPaperKey = "xiaoya.learning.pdf.warmPaper"

    static func loadSaved() -> LearningPDFDisplayMode {
        guard let raw = UserDefaults.standard.string(forKey: defaultsKey),
              let parsed = LearningPDFDisplayMode(rawValue: raw) else {
            return .twoUp
        }
        return parsed
    }

    func save() {
        UserDefaults.standard.set(rawValue, forKey: Self.defaultsKey)
    }

    static func loadWarmPaper() -> Bool {
        UserDefaults.standard.bool(forKey: warmPaperKey)
    }

    static func saveWarmPaper(_ enabled: Bool) {
        UserDefaults.standard.set(enabled, forKey: warmPaperKey)
    }

    /// Formats visible page range cleanly (e.g. "第 2–3 / 36 页" in two-up book spread).
    func formattedPageIndicator(currentPage: Int, totalPages: Int, displaysAsBook: Bool = true) -> String {
        let clamped = max(1, min(max(1, totalPages), currentPage))
        guard self == .twoUp, totalPages > 1 else {
            return "第 \(clamped) / \(totalPages) 页"
        }
        if displaysAsBook {
            if clamped == 1 {
                return "第 1 / \(totalPages) 页（封面）"
            }
            let left = clamped.isMultiple(of: 2) ? clamped : clamped - 1
            let right = min(totalPages, left + 1)
            return left == right ? "第 \(left) / \(totalPages) 页" : "第 \(left)–\(right) / \(totalPages) 页"
        } else {
            let left = clamped.isMultiple(of: 2) ? clamped - 1 : clamped
            let right = min(totalPages, left + 1)
            return left == right ? "第 \(left) / \(totalPages) 页" : "第 \(left)–\(right) / \(totalPages) 页"
        }
    }

    func canStepPrevious(from page: Int, displaysAsBook: Bool = true) -> Bool {
        if self == .twoUp, !displaysAsBook {
            return page > 2
        }
        return page > 1
    }

    func canStepNext(from page: Int, totalPages: Int, displaysAsBook: Bool = true) -> Bool {
        guard totalPages > 1 else { return false }
        if self == .twoUp {
            if displaysAsBook {
                if page == 1 { return totalPages >= 2 }
                let left = page.isMultiple(of: 2) ? page : page - 1
                return left + 2 <= totalPages
            } else {
                let left = page.isMultiple(of: 2) ? page - 1 : page
                return left + 2 <= totalPages
            }
        }
        return page < totalPages
    }
}

struct LearningPDFNavigationCommand: Equatable {
    enum Action: Equatable {
        case goToPage(Int)
        case stepNext
        case stepPrevious
        case firstPage
        case lastPage
    }

    let id = UUID()
    let action: Action
}

// MARK: - Download Progress Card (Shared by Fullscreen Modal & Embedded Preview)

private struct LearningPDFDownloadProgressCard: View {
    let receivedBytes: Int64
    let expectedBytes: Int64
    let accent: Color

    private var fraction: Double? {
        guard expectedBytes > 0, receivedBytes > 0 else { return nil }
        return min(1.0, max(0.0, Double(receivedBytes) / Double(expectedBytes)))
    }

    var body: some View {
        VStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(accent.opacity(0.12))
                    .frame(width: 44, height: 44)
                Image(systemName: "doc.richtext")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(accent)
            }

            Text("正在下载原书 PDF")
                .font(XiaoyaType.rounded(XiaoyaType.sectionTitle, weight: .bold))
                .foregroundStyle(XiaoyaPalette.ink)

            Group {
                if let fraction {
                    ProgressView(value: fraction)
                        .progressViewStyle(.linear)
                        .tint(accent)
                } else {
                    ProgressView()
                        .progressViewStyle(.linear)
                        .tint(accent)
                }
            }
            .frame(width: 320)

            Text(progressDetailText)
                .font(XiaoyaType.mono(XiaoyaType.subhead, weight: .semibold))
                .foregroundStyle(XiaoyaPalette.ink)

            Text("首次打开缓存在本机，之后再次打开 0 秒直达")
                .font(XiaoyaType.system(XiaoyaType.caption))
                .foregroundStyle(XiaoyaPalette.secondaryInk)
        }
        .padding(.horizontal, 32)
        .padding(.vertical, 28)
        .background(XiaoyaPalette.cardSurface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(XiaoyaPalette.hairline, lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(0.06), radius: 14, y: 4)
    }

    private var progressDetailText: String {
        if let fraction {
            let pct = Int((fraction * 100).rounded())
            return "\(pct)% · \(Self.formatMB(receivedBytes)) / \(Self.formatMB(expectedBytes))"
        }
        if receivedBytes > 0 {
            return "已下载 \(Self.formatMB(receivedBytes))…"
        }
        if expectedBytes > 0 {
            return "准备接收 · 共 \(Self.formatMB(expectedBytes))"
        }
        return "正在连接家庭书库…"
    }

    private static func formatMB(_ bytes: Int64) -> String {
        let mb = Double(max(0, bytes)) / (1024.0 * 1024.0)
        if mb < 0.1 {
            let kb = max(1, Int((Double(max(0, bytes)) / 1024.0).rounded()))
            return "\(kb) KB"
        }
        return String(format: "%.1f MB", mb)
    }
}

// MARK: - Non-Interactive AppKit Overlay Helpers (Warm Paper, Spine Shadow, Page Flip Host)

private final class XiaoyaPassThroughOverlayView: NSView {
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

private final class XiaoyaBookSpineShadowView: NSView {
    private let gradientLayer = CAGradientLayer()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        gradientLayer.startPoint = CGPoint(x: 0.0, y: 0.5)
        gradientLayer.endPoint = CGPoint(x: 1.0, y: 0.5)
        gradientLayer.colors = [
            NSColor.clear.cgColor,
            NSColor.black.withAlphaComponent(0.025).cgColor,
            NSColor.black.withAlphaComponent(0.11).cgColor,
            NSColor.black.withAlphaComponent(0.075).cgColor,
            NSColor.black.withAlphaComponent(0.02).cgColor,
            NSColor.clear.cgColor,
        ]
        gradientLayer.locations = [0.0, 0.28, 0.485, 0.525, 0.74, 1.0]
        layer?.addSublayer(gradientLayer)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        gradientLayer.frame = bounds
        CATransaction.commit()
    }
}

// MARK: - Interactive PDFView Subclass (Crisp Instant Paging + Smooth Wheel / Trackpad Flip)

final class XiaoyaInteractivePDFView: PDFView {
    /// Invoked immediately after the PDF page changes (e.g. to refresh spread spine shadow).
    var onDidFlipPage: (() -> Void)?

    private var accumulatedDelta: CGFloat = 0
    private var lastFlipTime: CFAbsoluteTime = 0

    func stepToNextPage() {
        guard canGoToNextPage else { return }
        let beforePage = currentPage
        goToNextPage(nil)
        if currentPage !== beforePage {
            onDidFlipPage?()
        }
    }

    func stepToPreviousPage() {
        guard canGoToPreviousPage else { return }
        let beforePage = currentPage
        goToPreviousPage(nil)
        if currentPage !== beforePage {
            onDidFlipPage?()
        }
    }

    override func scrollWheel(with event: NSEvent) {
        // Continuous modes use native smooth scrolling directly.
        if displayMode == .singlePageContinuous || displayMode == .twoUpContinuous {
            super.scrollWheel(with: event)
            return
        }

        // If user explicitly zoomed in beyond the viewport, let AppKit pan inside the page.
        if !autoScales, isZoomedBeyondViewport() {
            super.scrollWheel(with: event)
            return
        }

        // Ignore trackpad inertia tail so one flick turns strictly one page / spread.
        if !event.momentumPhase.isEmpty {
            return
        }

        if event.phase == .began || event.phase == .ended || event.phase == .cancelled {
            accumulatedDelta = 0
            if event.phase == .ended || event.phase == .cancelled {
                return
            }
        }

        let dx = event.scrollingDeltaX
        let dy = event.scrollingDeltaY
        let primaryDelta: CGFloat = abs(dx) > abs(dy) * 1.35 ? dx : dy
        guard abs(primaryDelta) > 0.01 else { return }

        let now = CFAbsoluteTimeGetCurrent()
        let isPrecise = event.hasPreciseScrollingDeltas
        let cooldown: CFAbsoluteTime = isPrecise ? 0.24 : 0.14
        if now - lastFlipTime < cooldown {
            accumulatedDelta = 0
            return
        }

        accumulatedDelta += primaryDelta
        let threshold: CGFloat = isPrecise ? 24.0 : 0.4

        if accumulatedDelta <= -threshold {
            if canGoToNextPage {
                stepToNextPage()
                lastFlipTime = now
            }
            accumulatedDelta = 0
        } else if accumulatedDelta >= threshold {
            if canGoToPreviousPage {
                stepToPreviousPage()
                lastFlipTime = now
            }
            accumulatedDelta = 0
        }
    }

    private func isZoomedBeyondViewport() -> Bool {
        guard let scrollView = subviews.compactMap({ $0 as? NSScrollView }).first,
              let docView = scrollView.documentView else {
            return false
        }
        let visible = scrollView.contentView.bounds.size
        let content = docView.frame.size
        return content.width > visible.width + 6 || content.height > visible.height + 6
    }
}

// MARK: - Native Full-Document PDFKit Reader (with Thumbnails, Crisp Paging, Warm Paper & Spine Shadow)

struct LearningNativePDFDocumentView: NSViewRepresentable {
    let fileURL: URL
    let initialPage: Int
    let displayMode: LearningPDFDisplayMode
    let displaysAsBook: Bool
    let warmPaper: Bool
    let zoomMultiplier: CGFloat?
    let showThumbnails: Bool
    let enableKeyboardShortcuts: Bool
    let navigationCommand: LearningPDFNavigationCommand?
    @Binding var currentPage: Int
    @Binding var actualPageCount: Int
    var onZoomDelta: ((CGFloat) -> Void)? = nil
    var onZoomReset: (() -> Void)? = nil

    private static let neutralDeskColor = NSColor(red: 0.976, green: 0.972, blue: 0.960, alpha: 1.0)
    private static let warmDeskColor = NSColor(red: 0.958, green: 0.938, blue: 0.892, alpha: 1.0)

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeNSView(context: Context) -> NSView {
        let container = NSView(frame: .zero)
        container.translatesAutoresizingMaskIntoConstraints = false

        let thumbnailView = PDFThumbnailView(frame: .zero)
        thumbnailView.translatesAutoresizingMaskIntoConstraints = false
        thumbnailView.thumbnailSize = CGSize(width: 110, height: 148)
        thumbnailView.backgroundColor = NSColor(red: 0.968, green: 0.962, blue: 0.948, alpha: 1.0)

        let divider = NSView(frame: .zero)
        divider.translatesAutoresizingMaskIntoConstraints = false
        divider.wantsLayer = true
        divider.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.08).cgColor

        // Stage host groups pdfView + spine shadow + hardware warm tint cleanly.
        let stageHost = NSView(frame: .zero)
        stageHost.translatesAutoresizingMaskIntoConstraints = false
        stageHost.wantsLayer = true
        let initialDeskColor = warmPaper ? Self.warmDeskColor : Self.neutralDeskColor
        stageHost.layer?.backgroundColor = initialDeskColor.cgColor

        let pdfView = XiaoyaInteractivePDFView(frame: .zero)
        pdfView.translatesAutoresizingMaskIntoConstraints = false
        pdfView.backgroundColor = initialDeskColor
        pdfView.minScaleFactor = 0.25
        pdfView.maxScaleFactor = 5.0
        pdfView.displaysAsBook = displaysAsBook
        pdfView.displaysPageBreaks = true
        pdfView.pageShadowsEnabled = true
        pdfView.pageBreakMargins = NSEdgeInsets(top: 12, left: 6, bottom: 12, right: 6)

        let spineShadow = XiaoyaBookSpineShadowView(frame: .zero)
        spineShadow.translatesAutoresizingMaskIntoConstraints = false
        spineShadow.isHidden = true

        // Pure hardware alpha-blended warm glaze (no CoreImage compositingFilter offscreen stall).
        let warmPaperOverlay = XiaoyaPassThroughOverlayView(frame: .zero)
        warmPaperOverlay.translatesAutoresizingMaskIntoConstraints = false
        warmPaperOverlay.wantsLayer = true
        warmPaperOverlay.layer?.backgroundColor = NSColor(red: 0.955, green: 0.855, blue: 0.620, alpha: 0.12).cgColor
        warmPaperOverlay.isHidden = !warmPaper

        stageHost.addSubview(pdfView)
        stageHost.addSubview(spineShadow)
        stageHost.addSubview(warmPaperOverlay)

        // Attach PDFThumbnailView lazily ONLY when visible so hidden sidebars do not rasterize thumbnails in RAM.
        thumbnailView.pdfView = showThumbnails ? pdfView : nil

        container.addSubview(thumbnailView)
        container.addSubview(divider)
        container.addSubview(stageHost)

        let thumbWidth = thumbnailView.widthAnchor.constraint(equalToConstant: showThumbnails ? 156 : 0)
        let dividerWidth = divider.widthAnchor.constraint(equalToConstant: showThumbnails ? 1 : 0)
        thumbnailView.isHidden = !showThumbnails
        divider.isHidden = !showThumbnails

        NSLayoutConstraint.activate([
            thumbnailView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            thumbnailView.topAnchor.constraint(equalTo: container.topAnchor),
            thumbnailView.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            thumbWidth,

            divider.leadingAnchor.constraint(equalTo: thumbnailView.trailingAnchor),
            divider.topAnchor.constraint(equalTo: container.topAnchor),
            divider.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            dividerWidth,

            stageHost.leadingAnchor.constraint(equalTo: divider.trailingAnchor),
            stageHost.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            stageHost.topAnchor.constraint(equalTo: container.topAnchor),
            stageHost.bottomAnchor.constraint(equalTo: container.bottomAnchor),

            pdfView.leadingAnchor.constraint(equalTo: stageHost.leadingAnchor),
            pdfView.trailingAnchor.constraint(equalTo: stageHost.trailingAnchor),
            pdfView.topAnchor.constraint(equalTo: stageHost.topAnchor),
            pdfView.bottomAnchor.constraint(equalTo: stageHost.bottomAnchor),

            spineShadow.centerXAnchor.constraint(equalTo: stageHost.centerXAnchor),
            spineShadow.topAnchor.constraint(equalTo: stageHost.topAnchor, constant: 12),
            spineShadow.bottomAnchor.constraint(equalTo: stageHost.bottomAnchor, constant: -12),
            spineShadow.widthAnchor.constraint(equalToConstant: 36),

            warmPaperOverlay.leadingAnchor.constraint(equalTo: stageHost.leadingAnchor),
            warmPaperOverlay.trailingAnchor.constraint(equalTo: stageHost.trailingAnchor),
            warmPaperOverlay.topAnchor.constraint(equalTo: stageHost.topAnchor),
            warmPaperOverlay.bottomAnchor.constraint(equalTo: stageHost.bottomAnchor),
        ])

        let coord = context.coordinator
        coord.stageHostView = stageHost
        coord.pdfView = pdfView
        coord.thumbnailView = thumbnailView
        coord.dividerView = divider
        coord.spineShadowView = spineShadow
        coord.warmPaperOverlayView = warmPaperOverlay
        coord.thumbnailWidthConstraint = thumbWidth
        coord.dividerWidthConstraint = dividerWidth
        coord.appliedWarmPaper = warmPaper
        coord.appliedShowThumbnails = showThumbnails
        pdfView.onDidFlipPage = { [weak coord] in
            coord?.updateSpineShadowVisibility()
        }
        coord.attachObservers(to: pdfView)
        if enableKeyboardShortcuts {
            coord.installKeyboardMonitor()
        }

        coord.loadDocumentIfNeeded(
            url: fileURL,
            initialPage: initialPage,
            displayMode: displayMode,
            displaysAsBook: displaysAsBook,
            zoomMultiplier: zoomMultiplier
        )
        return container
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        let coord = context.coordinator
        coord.parent = self

        guard let pdfView = coord.pdfView else { return }

        coord.loadDocumentIfNeeded(
            url: fileURL,
            initialPage: initialPage,
            displayMode: displayMode,
            displaysAsBook: displaysAsBook,
            zoomMultiplier: zoomMultiplier
        )
        coord.applyDisplayModeIfNeeded(displayMode, displaysAsBook: displaysAsBook, to: pdfView)
        coord.applyZoomIfNeeded(zoomMultiplier, to: pdfView)
        coord.applyWarmPaperIfNeeded(warmPaper, to: pdfView)
        coord.applyThumbnailsVisibilityIfNeeded(showThumbnails)

        if let cmd = navigationCommand, cmd.id != coord.lastHandledCommandId {
            coord.lastHandledCommandId = cmd.id
            coord.execute(cmd.action, on: pdfView)
        }
    }

    static func dismantleNSView(_ nsView: NSView, coordinator: Coordinator) {
        coordinator.teardown()
    }

    @MainActor
    final class Coordinator: NSObject {
        var parent: LearningNativePDFDocumentView
        weak var stageHostView: NSView?
        weak var pdfView: XiaoyaInteractivePDFView?
        weak var thumbnailView: PDFThumbnailView?
        weak var dividerView: NSView?
        weak var spineShadowView: NSView?
        weak var warmPaperOverlayView: NSView?
        var thumbnailWidthConstraint: NSLayoutConstraint?
        var dividerWidthConstraint: NSLayoutConstraint?

        private var loadedURL: URL?
        private var appliedDisplayMode: LearningPDFDisplayMode?
        private var appliedDisplaysAsBook: Bool?
        private var appliedZoomMultiplier: CGFloat?
        private var hasAppliedZoom = false
        var appliedWarmPaper: Bool?
        var appliedShowThumbnails: Bool?
        var lastHandledCommandId: UUID?
        private nonisolated(unsafe) var pageObserver: NSObjectProtocol?
        private nonisolated(unsafe) var keyMonitor: Any?

        init(parent: LearningNativePDFDocumentView) {
            self.parent = parent
        }

        deinit {
            let obs = pageObserver
            let mon = keyMonitor
            pageObserver = nil
            keyMonitor = nil
            if let obs {
                NotificationCenter.default.removeObserver(obs)
            }
            if let mon {
                if Thread.isMainThread {
                    NSEvent.removeMonitor(mon)
                } else {
                    nonisolated(unsafe) let monitorRef = mon
                    DispatchQueue.main.async {
                        NSEvent.removeMonitor(monitorRef)
                    }
                }
            }
        }

        func attachObservers(to pdfView: XiaoyaInteractivePDFView) {
            pageObserver = NotificationCenter.default.addObserver(
                forName: .PDFViewPageChanged,
                object: pdfView,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.syncCurrentPageFromView()
                }
            }
        }

        func installKeyboardMonitor() {
            guard keyMonitor == nil else { return }
            keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                self?.handleKeyEvent(event) ?? event
            }
        }

        func teardown() {
            if let pageObserver {
                NotificationCenter.default.removeObserver(pageObserver)
                self.pageObserver = nil
            }
            if let keyMonitor {
                NSEvent.removeMonitor(keyMonitor)
                self.keyMonitor = nil
            }
            thumbnailView?.pdfView = nil
            pdfView?.onDidFlipPage = nil
            pdfView?.document = nil
            loadedURL = nil
        }

        func loadDocumentIfNeeded(
            url: URL,
            initialPage: Int,
            displayMode: LearningPDFDisplayMode,
            displaysAsBook: Bool,
            zoomMultiplier: CGFloat?
        ) {
            guard let pdfView, loadedURL != url else { return }
            loadedURL = url
            guard let doc = PDFDocument(url: url) else { return }

            appliedDisplayMode = nil
            appliedDisplaysAsBook = nil
            hasAppliedZoom = false
            pdfView.document = doc
            applyDisplayModeIfNeeded(displayMode, displaysAsBook: displaysAsBook, to: pdfView)
            applyZoomIfNeeded(zoomMultiplier, to: pdfView)

            let count = max(1, doc.pageCount)
            let targetIndex = max(0, min(count - 1, initialPage - 1))
            if let targetPage = doc.page(at: targetIndex) {
                pdfView.go(to: targetPage)
                DispatchQueue.main.async { [weak pdfView, weak self] in
                    guard let pdfView, let self,
                          let currentDoc = pdfView.document,
                          let page = currentDoc.page(at: targetIndex) else { return }
                    if self.appliedZoomMultiplier == nil {
                        pdfView.autoScales = true
                    }
                    pdfView.go(to: page)
                    self.syncCurrentPageFromView()
                }
            }

            Task { @MainActor [weak self] in
                guard let self else { return }
                self.parent.actualPageCount = count
                self.parent.currentPage = targetIndex + 1
            }
        }

        func applyDisplayModeIfNeeded(_ mode: LearningPDFDisplayMode, displaysAsBook: Bool, to pdfView: XiaoyaInteractivePDFView) {
            guard appliedDisplayMode != mode || appliedDisplaysAsBook != displaysAsBook else { return }
            let anchorPage = pdfView.currentPage
            appliedDisplayMode = mode
            appliedDisplaysAsBook = displaysAsBook

            pdfView.displayMode = mode.pdfDisplayMode
            pdfView.displaysAsBook = (mode == .twoUp) ? displaysAsBook : false
            pdfView.displaysPageBreaks = (mode != .singlePage)
            pdfView.pageBreakMargins = mode == .twoUp
                ? NSEdgeInsets(top: 12, left: 4, bottom: 12, right: 4)
                : NSEdgeInsets(top: 16, left: 16, bottom: 16, right: 16)

            if parent.zoomMultiplier == nil {
                pdfView.autoScales = true
            }
            if let anchorPage {
                DispatchQueue.main.async { [weak pdfView, weak self] in
                    pdfView?.go(to: anchorPage)
                    self?.updateSpineShadowVisibility()
                }
            } else {
                updateSpineShadowVisibility()
            }
        }

        func applyZoomIfNeeded(_ multiplier: CGFloat?, to pdfView: XiaoyaInteractivePDFView) {
            if hasAppliedZoom && appliedZoomMultiplier == multiplier {
                return
            }
            hasAppliedZoom = true
            appliedZoomMultiplier = multiplier

            if let multiplier {
                pdfView.autoScales = false
                let fit = max(0.1, pdfView.scaleFactorForSizeToFit)
                let target = fit * max(0.5, min(3.0, multiplier))
                pdfView.scaleFactor = max(pdfView.minScaleFactor, min(pdfView.maxScaleFactor, target))
            } else {
                pdfView.autoScales = true
            }
            updateSpineShadowVisibility()
        }

        func applyWarmPaperIfNeeded(_ enabled: Bool, to pdfView: XiaoyaInteractivePDFView) {
            guard appliedWarmPaper != enabled else { return }
            appliedWarmPaper = enabled
            warmPaperOverlayView?.isHidden = !enabled
            let deskColor = enabled
                ? LearningNativePDFDocumentView.warmDeskColor
                : LearningNativePDFDocumentView.neutralDeskColor
            pdfView.backgroundColor = deskColor
            stageHostView?.layer?.backgroundColor = deskColor.cgColor
        }

        func applyThumbnailsVisibilityIfNeeded(_ visible: Bool) {
            guard appliedShowThumbnails != visible else { return }
            appliedShowThumbnails = visible
            thumbnailView?.pdfView = visible ? pdfView : nil
            thumbnailView?.isHidden = !visible
            dividerView?.isHidden = !visible
            thumbnailWidthConstraint?.constant = visible ? 156 : 0
            dividerWidthConstraint?.constant = visible ? 1 : 0
        }

        func execute(_ action: LearningPDFNavigationCommand.Action, on pdfView: XiaoyaInteractivePDFView) {
            switch action {
            case .goToPage(let pageNum):
                guard let doc = pdfView.document, doc.pageCount > 0 else { return }
                let idx = max(0, min(doc.pageCount - 1, pageNum - 1))
                if let page = doc.page(at: idx) {
                    pdfView.go(to: page)
                    syncCurrentPageFromView(deferBindingUpdate: true)
                }
            case .stepNext:
                if pdfView.canGoToNextPage {
                    pdfView.stepToNextPage()
                    syncCurrentPageFromView(deferBindingUpdate: true)
                }
            case .stepPrevious:
                if pdfView.canGoToPreviousPage {
                    pdfView.stepToPreviousPage()
                    syncCurrentPageFromView(deferBindingUpdate: true)
                }
            case .firstPage:
                pdfView.goToFirstPage(nil)
                syncCurrentPageFromView(deferBindingUpdate: true)
            case .lastPage:
                pdfView.goToLastPage(nil)
                syncCurrentPageFromView(deferBindingUpdate: true)
            }
        }

        func updateSpineShadowVisibility() {
            guard let pdfView, let spineShadowView else { return }
            let isTwoUpFit = (pdfView.displayMode == .twoUp) && pdfView.autoScales
            let showingTwoPages = pdfView.visiblePages.count >= 2
            spineShadowView.isHidden = !(isTwoUpFit && showingTwoPages)
        }

        private func syncCurrentPageFromView(deferBindingUpdate: Bool = false) {
            updateSpineShadowVisibility()
            guard let pdfView,
                  let doc = pdfView.document,
                  let page = pdfView.currentPage else { return }
            let oneBased = doc.index(for: page) + 1
            guard oneBased >= 1, oneBased <= doc.pageCount else { return }
            guard parent.currentPage != oneBased else { return }
            if deferBindingUpdate {
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.parent.currentPage != oneBased else { return }
                    self.parent.currentPage = oneBased
                }
            } else {
                parent.currentPage = oneBased
            }
        }

        private func handleKeyEvent(_ event: NSEvent) -> NSEvent? {
            guard let pdfView,
                  !pdfView.isHiddenOrHasHiddenAncestor,
                  let window = pdfView.window,
                  window.isKeyWindow else {
                return event
            }
            if window.firstResponder is NSTextView {
                return event
            }

            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)

            // Cmd +, Cmd -, Cmd 0 zoom shortcuts
            if flags == .command, let chars = event.charactersIgnoringModifiers {
                switch chars {
                case "=", "+":
                    parent.onZoomDelta?(0.25)
                    return nil
                case "-":
                    parent.onZoomDelta?(-0.25)
                    return nil
                case "0":
                    parent.onZoomReset?()
                    return nil
                default:
                    return event
                }
            }

            guard flags.isEmpty || flags == .shift else {
                return event
            }

            let isContinuous = (pdfView.displayMode == .singlePageContinuous || pdfView.displayMode == .twoUpContinuous)
            switch event.keyCode {
            case 123: // Left Arrow
                pdfView.stepToPreviousPage()
                return nil
            case 124: // Right Arrow
                pdfView.stepToNextPage()
                return nil
            case 126: // Up Arrow
                guard !isContinuous else { return event }
                pdfView.stepToPreviousPage()
                return nil
            case 125: // Down Arrow
                guard !isContinuous else { return event }
                pdfView.stepToNextPage()
                return nil
            case 116: // Page Up
                pdfView.stepToPreviousPage()
                return nil
            case 121: // Page Down
                pdfView.stepToNextPage()
                return nil
            case 49: // Space / Shift+Space
                if flags.contains(.shift) {
                    pdfView.stepToPreviousPage()
                } else {
                    pdfView.stepToNextPage()
                }
                return nil
            case 115: // Home
                pdfView.goToFirstPage(nil)
                return nil
            case 119: // End
                pdfView.goToLastPage(nil)
                return nil
            default:
                return event
            }
        }
    }
}

// MARK: - Single-Page PDF Canvas (Strictly for Question-Reference Mode)

struct LearningPDFSinglePageView: NSViewRepresentable {
    let data: Data
    var zoomMultiplier: CGFloat? = nil

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> PDFView {
        let view = PDFView()
        view.displayMode = .singlePage
        view.displaysPageBreaks = false
        view.minScaleFactor = 0.25
        view.maxScaleFactor = 5.0
        view.backgroundColor = NSColor(red: 0.976, green: 0.972, blue: 0.960, alpha: 1.0)
        view.document = PDFDocument(data: data)
        context.coordinator.loadedData = data
        applyZoom(to: view)
        return view
    }

    func updateNSView(_ nsView: PDFView, context: Context) {
        if context.coordinator.loadedData != data {
            context.coordinator.loadedData = data
            nsView.document = PDFDocument(data: data)
        }
        applyZoom(to: nsView)
    }

    static func dismantleNSView(_ nsView: PDFView, coordinator: Coordinator) {
        nsView.document = nil
        coordinator.loadedData = nil
    }

    private func applyZoom(to view: PDFView) {
        if let zoomMultiplier {
            view.autoScales = false
            let fit = max(0.1, view.scaleFactorForSizeToFit)
            let target = fit * max(0.5, min(3.0, zoomMultiplier))
            view.scaleFactor = max(view.minScaleFactor, min(view.maxScaleFactor, target))
        } else {
            view.autoScales = true
        }
    }

    final class Coordinator {
        var loadedData: Data?
    }
}

// MARK: - Embedded PDF Preview Pane (for Standalone `pdf` Resource Detail)

struct LearningBookPDFPreviewPane: View {
    @ObservedObject var controller: LearningResourcesController
    let bookId: String
    let title: String
    let pdfSummary: PlatformResourcePDFSummary
    let allowFullPreview: Bool
    let accent: Color
    var onOpenFullscreen: ((Int) -> Void)? = nil

    @State private var currentPage: Int = 1
    @State private var actualPageCount: Int = 1
    @State private var pdfFileURL: URL?
    @State private var loadError: String?
    @State private var isLoading = false
    @State private var downloadReceivedBytes: Int64 = 0
    @State private var downloadExpectedBytes: Int64 = 0
    @State private var navCommand: LearningPDFNavigationCommand?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: "doc.richtext")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(accent)
                Text(XiaoyaTextSanitizer.clean(title))
                    .font(XiaoyaType.rounded(XiaoyaType.sectionTitle, weight: .bold))
                    .foregroundStyle(XiaoyaPalette.ink)
                Spacer()
                if allowFullPreview {
                    HStack(spacing: 8) {
                        Button {
                            navCommand = LearningPDFNavigationCommand(action: .stepPrevious)
                        } label: {
                            Image(systemName: "chevron.left")
                        }
                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                        .disabled(currentPage <= 1 || pdfFileURL == nil)
                        .xiaoyaPointerHover(enabled: currentPage > 1 && pdfFileURL != nil)

                        Text("第 \(currentPage) / \(max(actualPageCount, pdfSummary.pageCount)) 页")
                            .font(XiaoyaType.mono(XiaoyaType.subhead, weight: .semibold))
                            .foregroundStyle(XiaoyaPalette.ink)
                            .frame(minWidth: 100)

                        Button {
                            navCommand = LearningPDFNavigationCommand(action: .stepNext)
                        } label: {
                            Image(systemName: "chevron.right")
                        }
                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                        .disabled(currentPage >= max(actualPageCount, pdfSummary.pageCount) || pdfFileURL == nil)
                        .xiaoyaPointerHover(enabled: currentPage < max(actualPageCount, pdfSummary.pageCount) && pdfFileURL != nil)

                        if let onOpenFullscreen {
                            Button {
                                onOpenFullscreen(currentPage)
                            } label: {
                                Label("全屏阅读", systemImage: "arrow.up.left.and.arrow.down.right")
                            }
                            .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent))
                            .xiaoyaPointerHover()
                        }
                    }
                }
            }

            if !allowFullPreview {
                VStack(alignment: .leading, spacing: 8) {
                    Label("当前设为纸书阅读模式", systemImage: "lock.fill")
                        .font(XiaoyaType.rounded(XiaoyaType.body, weight: .semibold))
                        .foregroundStyle(XiaoyaPalette.statusAmber)
                    Text("请直接使用纸质书阅读；完成阅读进入回顾时，仍可按题回看原页。")
                        .font(XiaoyaType.system(XiaoyaType.subhead))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(XiaoyaPalette.cardSurface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(XiaoyaPalette.hairline, lineWidth: 1))
            } else if let loadError {
                VStack(alignment: .leading, spacing: 8) {
                    Label("原书加载失败", systemImage: "exclamationmark.triangle")
                        .font(XiaoyaType.rounded(XiaoyaType.body, weight: .semibold))
                        .foregroundStyle(XiaoyaPalette.statusCoral)
                    Text(XiaoyaTextSanitizer.clean(loadError))
                        .font(XiaoyaType.system(XiaoyaType.subhead))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                    Button("重试加载") {
                        Task { await loadDocument() }
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                    .xiaoyaPointerHover()
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(XiaoyaPalette.cardSurface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            } else if let pdfFileURL {
                LearningNativePDFDocumentView(
                    fileURL: pdfFileURL,
                    initialPage: currentPage,
                    displayMode: .continuous,
                    displaysAsBook: false,
                    warmPaper: LearningPDFDisplayMode.loadWarmPaper(),
                    zoomMultiplier: nil,
                    showThumbnails: false,
                    enableKeyboardShortcuts: false,
                    navigationCommand: navCommand,
                    currentPage: $currentPage,
                    actualPageCount: $actualPageCount
                )
                .frame(maxWidth: .infinity, minHeight: 420, maxHeight: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(XiaoyaPalette.hairline, lineWidth: 1))
            } else {
                LearningPDFDownloadProgressCard(
                    receivedBytes: downloadReceivedBytes,
                    expectedBytes: downloadExpectedBytes > 0 ? downloadExpectedBytes : Int64(pdfSummary.byteSize),
                    accent: accent
                )
                .frame(maxWidth: .infinity, minHeight: 360)
            }
        }
        .onAppear {
            actualPageCount = max(1, pdfSummary.pageCount)
            downloadExpectedBytes = Int64(pdfSummary.byteSize)
            currentPage = controller.savedPDFPage(
                bookId: bookId,
                revision: pdfSummary.revision,
                pageCount: pdfSummary.pageCount
            )
        }
        .onChange(of: currentPage) { _, newPage in
            controller.savePDFPage(newPage, bookId: bookId, revision: pdfSummary.revision)
        }
        .onChange(of: controller.pdfReader == nil) { _, closed in
            guard closed else { return }
            let synced = controller.savedPDFPage(
                bookId: bookId,
                revision: pdfSummary.revision,
                pageCount: max(actualPageCount, pdfSummary.pageCount)
            )
            if synced != currentPage {
                navCommand = LearningPDFNavigationCommand(action: .goToPage(synced))
            }
        }
        .task(id: "\(bookId)-\(pdfSummary.revision)-\(allowFullPreview)") {
            guard allowFullPreview else { return }
            await loadDocument()
        }
    }

    private func loadDocument() async {
        isLoading = true
        loadError = nil
        downloadReceivedBytes = 0
        downloadExpectedBytes = Int64(pdfSummary.byteSize)
        defer { isLoading = false }
        do {
            let loadedURL = try await controller.loadBookPDFFile(
                bookId: bookId,
                revision: pdfSummary.revision
            ) { written, expected in
                Task { @MainActor in
                    downloadReceivedBytes = written
                    if expected > 0 {
                        downloadExpectedBytes = expected
                    }
                }
            }
            guard !Task.isCancelled else { return }
            pdfFileURL = loadedURL
        } catch is CancellationError {
            return
        } catch {
            guard !Task.isCancelled else { return }
            loadError = LearningResourcesController.describe(error)
        }
    }
}

// MARK: - Dedicated Fullscreen-Capable & Draggable/Resizable Native PDF Reader Modal

private struct LearningPDFWindowFrameState: Codable, Equatable {
    var isFullscreen: Bool
    var x: Double
    var y: Double
    var width: Double
    var height: Double

    private static let storageKey = "xiaoya.learning.pdfWindowFrame.v1"

    static func load() -> LearningPDFWindowFrameState? {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode(LearningPDFWindowFrameState.self, from: data),
              decoded.width.isFinite, decoded.height.isFinite,
              decoded.x.isFinite, decoded.y.isFinite,
              decoded.width > 200, decoded.height > 200 else {
            return nil
        }
        return decoded
    }

    func save() {
        guard width.isFinite, height.isFinite, x.isFinite, y.isFinite else { return }
        if let data = try? JSONEncoder().encode(self) {
            UserDefaults.standard.set(data, forKey: Self.storageKey)
        }
    }
}

private enum PDFWindowResizeEdge: CaseIterable, Hashable {
    case top, bottom, left, right
    case topLeft, topRight, bottomLeft, bottomRight

    var includesLeft: Bool { self == .left || self == .topLeft || self == .bottomLeft }
    var includesRight: Bool { self == .right || self == .topRight || self == .bottomRight }
    var includesTop: Bool { self == .top || self == .topLeft || self == .topRight }
    var includesBottom: Bool { self == .bottom || self == .bottomLeft || self == .bottomRight }

    @MainActor
    var cursor: NSCursor {
        switch self {
        case .top: return .frameResize(position: .top, directions: .all)
        case .bottom: return .frameResize(position: .bottom, directions: .all)
        case .left: return .frameResize(position: .left, directions: .all)
        case .right: return .frameResize(position: .right, directions: .all)
        case .topLeft: return .frameResize(position: .topLeft, directions: .all)
        case .topRight: return .frameResize(position: .topRight, directions: .all)
        case .bottomLeft: return .frameResize(position: .bottomLeft, directions: .all)
        case .bottomRight: return .frameResize(position: .bottomRight, directions: .all)
        }
    }
}

struct LearningFullScreenPDFModal: View {
    @ObservedObject var controller: LearningResourcesController
    let context: LearningPDFReaderContext
    let accent: Color
    let onClose: () -> Void

    @State private var isFullscreen: Bool = LearningPDFWindowFrameState.load()?.isFullscreen ?? false
    @State private var floatingFrame: CGRect? = {
        guard let saved = LearningPDFWindowFrameState.load() else { return nil }
        return CGRect(x: saved.x, y: saved.y, width: saved.width, height: saved.height)
    }()
    @State private var dragStartFrame: CGRect? = nil
    @State private var dragDetachedFromFullscreen = false
    @State private var resizeStartFrame: CGRect? = nil
    @State private var activeResizeEdge: PDFWindowResizeEdge? = nil
    @State private var hoveredResizeEdge: PDFWindowResizeEdge? = nil

    @State private var displayMode: LearningPDFDisplayMode = LearningPDFDisplayMode.loadSaved()
    @State private var displaysAsBook: Bool = true
    @State private var warmPaper: Bool = LearningPDFDisplayMode.loadWarmPaper()
    @State private var showThumbnails = false
    @State private var currentPage: Int = 1
    @State private var actualPageCount: Int = 1
    @State private var initialTargetPage: Int = 1
    @State private var refPageIndex: Int = 0
    @State private var zoomMultiplier: CGFloat? = nil

    // Full-document book mode state + real download progress
    @State private var pdfFileURL: URL?
    @State private var downloadReceivedBytes: Int64 = 0
    @State private var downloadExpectedBytes: Int64 = 0
    @State private var navCommand: LearningPDFNavigationCommand?

    // Scrubber drag preview state
    @State private var isScrubbing = false
    @State private var scrubPage: Double = 1

    // Transient page-turn toast pill
    @State private var hasCompletedInitialLoad = false
    @State private var showPageTurnToast = false
    @State private var toastHideTask: Task<Void, Never>?

    // Hover states for left/right floating canvas edge buttons
    @State private var hoverLeftEdge = false
    @State private var hoverRightEdge = false

    // Single-page question-reference mode state
    @State private var refPageData: Data?
    @State private var loadError: String?
    @State private var errorIs409 = false
    @State private var isLoading = false

    private static let minWindowWidth: CGFloat = 680
    private static let minWindowHeight: CGFloat = 480

    private var isBookPreviewMode: Bool {
        switch context.mode {
        case .bookPreview, .learningFile: return true
        case .questionReference: return false
        }
    }

    private var totalPages: Int {
        switch context.mode {
        case .bookPreview(_, let summary, _, _):
            return max(1, max(summary.pageCount, actualPageCount))
        case .learningFile(let file, _):
            return max(1, max(file.pageCount ?? 1, actualPageCount))
        case .questionReference(_, let q, _):
            return max(1, q.sourcePages?.count ?? 1)
        }
    }

    private var allowFullPreview: Bool {
        switch context.mode {
        case .bookPreview(_, _, let allow, _): return allow
        case .learningFile, .questionReference: return true
        }
    }

    private var currentTaskKey: String {
        switch context.mode {
        case .bookPreview(let bookId, let summary, let allow, _):
            return "book-full:\(bookId):\(summary.revision):\(allow)"
        case .learningFile(let file, _):
            return "lf-full:\(file.id):\(file.updatedAt)"
        case .questionReference(let logId, let q, let rev):
            return "ref:\(logId):\(q.id):\(rev ?? ""):\(refPageIndex)"
        }
    }

    // MARK: - Window Frame Math & Persistence

    private func defaultFloatingFrame(in stage: CGSize) -> CGRect {
        let marginX: CGFloat = min(56, max(16, stage.width * 0.04))
        let marginY: CGFloat = min(52, max(16, stage.height * 0.04))
        let width = min(1320, max(320, stage.width - marginX * 2))
        let height = min(900, max(280, stage.height - marginY * 2))
        return CGRect(
            x: max(0, ((stage.width - width) / 2).rounded()),
            y: max(0, ((stage.height - height) / 2).rounded()),
            width: width.rounded(),
            height: height.rounded()
        )
    }

    private func clampedFloatingFrame(_ rect: CGRect, in stage: CGSize) -> CGRect {
        guard stage.width > 120, stage.height > 120 else { return rect }
        let minW = min(Self.minWindowWidth, max(320, stage.width - 24))
        let minH = min(Self.minWindowHeight, max(260, stage.height - 24))
        let w = min(stage.width, max(minW, rect.width))
        let h = min(stage.height, max(minH, rect.height))
        let minVisibleX = min(180, w * 0.5)
        let minX = -(w - minVisibleX)
        let maxX = stage.width - minVisibleX
        let maxY = max(0, stage.height - 56)
        let x = min(maxX, max(minX, rect.origin.x))
        let y = min(maxY, max(0, rect.origin.y))
        return CGRect(x: x.rounded(), y: y.rounded(), width: w.rounded(), height: h.rounded())
    }

    private func resolvedFloatingFrame(in stage: CGSize) -> CGRect {
        let base = floatingFrame ?? defaultFloatingFrame(in: stage)
        return clampedFloatingFrame(base, in: stage)
    }

    private func persistWindowState(frame: CGRect, fullscreen: Bool) {
        LearningPDFWindowFrameState(
            isFullscreen: fullscreen,
            x: Double(frame.origin.x),
            y: Double(frame.origin.y),
            width: Double(frame.size.width),
            height: Double(frame.size.height)
        ).save()
    }

    private func toggleFullscreen(in stage: CGSize) {
        let currentFloating = resolvedFloatingFrame(in: stage)
        floatingFrame = currentFloating
        let nextFullscreen = !isFullscreen
        withAnimation(XiaoyaMotion.panel) {
            isFullscreen = nextFullscreen
        }
        persistWindowState(frame: currentFloating, fullscreen: nextFullscreen)
    }

    private func updateResizeCursor() {
        if let edge = activeResizeEdge ?? hoveredResizeEdge, !isFullscreen {
            edge.cursor.set()
        } else {
            NSCursor.arrow.set()
        }
    }

    private func titleBarDragGesture(in stage: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 4, coordinateSpace: .named("pdfModalStage"))
            .onChanged { value in
                if isFullscreen {
                    let distance = hypot(value.translation.width, value.translation.height)
                    guard distance >= 8 else { return }
                    let restored = resolvedFloatingFrame(in: stage)
                    let anchorRatio = stage.width > 0 ? min(0.88, max(0.12, value.startLocation.x / stage.width)) : 0.5
                    let detachedX = value.location.x - restored.width * anchorRatio
                    let detachedY = max(0, value.location.y - min(28, max(12, value.startLocation.y)))
                    let detached = clampedFloatingFrame(
                        CGRect(x: detachedX, y: detachedY, width: restored.width, height: restored.height),
                        in: stage
                    )
                    isFullscreen = false
                    dragDetachedFromFullscreen = true
                    dragStartFrame = CGRect(
                        x: detached.origin.x - value.translation.width,
                        y: detached.origin.y - value.translation.height,
                        width: detached.width,
                        height: detached.height
                    )
                    floatingFrame = detached
                    return
                }
                if dragStartFrame == nil {
                    dragStartFrame = resolvedFloatingFrame(in: stage)
                }
                guard let start = dragStartFrame else { return }
                let moved = CGRect(
                    x: start.origin.x + value.translation.width,
                    y: start.origin.y + value.translation.height,
                    width: start.width,
                    height: start.height
                )
                floatingFrame = clampedFloatingFrame(moved, in: stage)
            }
            .onEnded { _ in
                if let finalFrame = floatingFrame {
                    persistWindowState(frame: finalFrame, fullscreen: isFullscreen)
                } else if dragDetachedFromFullscreen {
                    persistWindowState(frame: resolvedFloatingFrame(in: stage), fullscreen: isFullscreen)
                }
                dragStartFrame = nil
                dragDetachedFromFullscreen = false
            }
    }

    private func resizeGesture(for edge: PDFWindowResizeEdge, in stage: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 1, coordinateSpace: .named("pdfModalStage"))
            .onChanged { value in
                guard !isFullscreen else { return }
                if resizeStartFrame == nil {
                    resizeStartFrame = resolvedFloatingFrame(in: stage)
                    activeResizeEdge = edge
                    updateResizeCursor()
                }
                guard let start = resizeStartFrame else { return }
                let minW = min(Self.minWindowWidth, max(320, stage.width - 24))
                let minH = min(Self.minWindowHeight, max(260, stage.height - 24))
                let dx = value.translation.width
                let dy = value.translation.height

                var newMinX = start.minX
                var newMaxX = start.maxX
                var newMinY = start.minY
                var newMaxY = start.maxY

                if edge.includesRight {
                    newMaxX = min(stage.width, max(start.minX + minW, start.maxX + dx))
                }
                if edge.includesLeft {
                    newMinX = max(0, min(start.maxX - minW, start.minX + dx))
                }
                if edge.includesBottom {
                    newMaxY = min(stage.height, max(start.minY + minH, start.maxY + dy))
                }
                if edge.includesTop {
                    newMinY = max(0, min(start.maxY - minH, start.minY + dy))
                }

                floatingFrame = CGRect(
                    x: newMinX.rounded(),
                    y: newMinY.rounded(),
                    width: max(minW, (newMaxX - newMinX).rounded()),
                    height: max(minH, (newMaxY - newMinY).rounded())
                )
            }
            .onEnded { _ in
                if let finalFrame = floatingFrame {
                    persistWindowState(frame: finalFrame, fullscreen: isFullscreen)
                }
                resizeStartFrame = nil
                activeResizeEdge = nil
                updateResizeCursor()
            }
    }

    var body: some View {
        GeometryReader { proxy in
            let stage = proxy.size
            let activeFrame: CGRect = isFullscreen
                ? CGRect(origin: .zero, size: stage)
                : resolvedFloatingFrame(in: stage)
            let isCompactToolbar = activeFrame.width < 1060

            ZStack(alignment: .topLeading) {
                Color.black.opacity(isFullscreen ? 0.92 : 0.34)
                    .ignoresSafeArea()

                VStack(spacing: 0) {
                    toolbar(stage: stage, compactLabels: isCompactToolbar)
                    XiaoyaHairlineDivider()
                    readerBody
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(XiaoyaPalette.stagePaper)
                    if allowFullPreview, isBookPreviewMode, pdfFileURL != nil, totalPages > 1 {
                        XiaoyaHairlineDivider()
                        bottomScrubberBar
                    }
                }
                .background(XiaoyaPalette.cardSurface)
                .clipShape(RoundedRectangle(cornerRadius: isFullscreen ? 0 : 18, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: isFullscreen ? 0 : 18, style: .continuous)
                        .stroke(isFullscreen ? Color.clear : XiaoyaPalette.strongHairline, lineWidth: 1)
                )
                .overlay(alignment: .bottomTrailing) {
                    if !isFullscreen {
                        resizeCornerIndicator
                    }
                }
                .shadow(
                    color: isFullscreen ? .clear : Color.black.opacity(0.28),
                    radius: isFullscreen ? 0 : 28,
                    x: 0,
                    y: isFullscreen ? 0 : 12
                )
                .overlay {
                    if !isFullscreen {
                        resizeHandlesOverlay(in: stage)
                            .padding(-4)
                    }
                }
                .frame(width: max(1, activeFrame.width), height: max(1, activeFrame.height))
                .offset(x: activeFrame.minX, y: activeFrame.minY)
            }
            .coordinateSpace(name: "pdfModalStage")
            .onChange(of: stage) { _, newStage in
                if let existing = floatingFrame {
                    floatingFrame = clampedFloatingFrame(existing, in: newStage)
                }
            }
        }
        .onAppear {
            switch context.mode {
            case .bookPreview(let bookId, let summary, _, let initPage):
                let clamped = max(1, min(max(1, summary.pageCount), initPage))
                actualPageCount = max(1, summary.pageCount)
                downloadExpectedBytes = Int64(summary.byteSize)
                displaysAsBook = controller.savedPDFDisplaysAsBook(bookId: bookId)
                initialTargetPage = clamped
                currentPage = clamped
                scrubPage = Double(clamped)
            case .learningFile(let file, let initPage):
                let pages = max(1, file.pageCount ?? 1)
                let clamped = max(1, min(pages, initPage))
                actualPageCount = pages
                downloadExpectedBytes = Int64(file.byteSize)
                displaysAsBook = controller.savedPDFDisplaysAsBook(bookId: "lf_\(file.id)")
                initialTargetPage = clamped
                currentPage = clamped
                scrubPage = Double(clamped)
            case .questionReference:
                break
            }
        }
        .onDisappear {
            toastHideTask?.cancel()
            toastHideTask = nil
            activeResizeEdge = nil
            hoveredResizeEdge = nil
            NSCursor.arrow.set()
        }
        .onChange(of: currentPage) { oldPage, newPage in
            if !isScrubbing {
                scrubPage = Double(newPage)
            }
            switch context.mode {
            case .bookPreview(let bookId, let summary, _, _):
                controller.savePDFPage(newPage, bookId: bookId, revision: summary.revision)
                if hasCompletedInitialLoad, oldPage != newPage, !isScrubbing {
                    flashPageTurnToast()
                }
            case .learningFile(let file, _):
                controller.savePDFPage(newPage, bookId: "lf_\(file.id)", revision: String(file.updatedAt))
                if hasCompletedInitialLoad, oldPage != newPage, !isScrubbing {
                    flashPageTurnToast()
                }
            case .questionReference:
                break
            }
        }
        .onChange(of: displayMode) { _, newMode in
            newMode.save()
        }
        .onChange(of: warmPaper) { _, enabled in
            LearningPDFDisplayMode.saveWarmPaper(enabled)
        }
        .onChange(of: displaysAsBook) { _, enabled in
            switch context.mode {
            case .bookPreview(let bookId, _, _, _):
                controller.savePDFDisplaysAsBook(enabled, bookId: bookId)
            case .learningFile(let file, _):
                controller.savePDFDisplaysAsBook(enabled, bookId: "lf_\(file.id)")
            case .questionReference:
                break
            }
        }
        .task(id: currentTaskKey) {
            await loadActiveContent()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .ignoresSafeArea()
        .onExitCommand {
            onClose()
        }
    }

    // MARK: - Window Resize Chrome (8 Edges & Corners)

    private var resizeCornerIndicator: some View {
        let isHighlighted = activeResizeEdge == .bottomRight || hoveredResizeEdge == .bottomRight
        return Canvas { ctx, size in
            let strokeColor = XiaoyaPalette.secondaryInk.opacity(isHighlighted ? 0.55 : 0.24)
            for offset in stride(from: CGFloat(4), through: CGFloat(10), by: 3) {
                var path = Path()
                path.move(to: CGPoint(x: size.width - offset, y: size.height - 2))
                path.addLine(to: CGPoint(x: size.width - 2, y: size.height - offset))
                ctx.stroke(path, with: .color(strokeColor), style: StrokeStyle(lineWidth: 1.1, lineCap: .round))
            }
        }
        .frame(width: 14, height: 14)
        .padding(.trailing, 5)
        .padding(.bottom, 5)
        .allowsHitTesting(false)
    }

    private func resizeHandleView(_ edge: PDFWindowResizeEdge, in stage: CGSize) -> some View {
        Color.clear
            .contentShape(Rectangle())
            .onHover { hovering in
                if hovering {
                    hoveredResizeEdge = edge
                } else if hoveredResizeEdge == edge {
                    hoveredResizeEdge = nil
                }
                updateResizeCursor()
            }
            .gesture(resizeGesture(for: edge, in: stage))
    }

    private func resizeHandlesOverlay(in stage: CGSize) -> some View {
        let edgeThickness: CGFloat = 8
        let cornerSize: CGFloat = 16
        return ZStack {
            // 4 edges (inset from corners)
            VStack(spacing: 0) {
                resizeHandleView(.top, in: stage)
                    .frame(height: edgeThickness)
                    .padding(.horizontal, cornerSize)
                Spacer(minLength: 0)
                resizeHandleView(.bottom, in: stage)
                    .frame(height: edgeThickness)
                    .padding(.horizontal, cornerSize)
            }
            HStack(spacing: 0) {
                resizeHandleView(.left, in: stage)
                    .frame(width: edgeThickness)
                    .padding(.vertical, cornerSize)
                Spacer(minLength: 0)
                resizeHandleView(.right, in: stage)
                    .frame(width: edgeThickness)
                    .padding(.vertical, cornerSize)
            }
            // 4 corners on top of edges
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    resizeHandleView(.topLeft, in: stage)
                        .frame(width: cornerSize, height: cornerSize)
                    Spacer(minLength: 0)
                    resizeHandleView(.topRight, in: stage)
                        .frame(width: cornerSize, height: cornerSize)
                }
                Spacer(minLength: 0)
                HStack(spacing: 0) {
                    resizeHandleView(.bottomLeft, in: stage)
                        .frame(width: cornerSize, height: cornerSize)
                    Spacer(minLength: 0)
                    resizeHandleView(.bottomRight, in: stage)
                        .frame(width: cornerSize, height: cornerSize)
                }
            }
        }
    }

    // MARK: - Top Toolbar (Draggable Titlebar)

    private func toolbar(stage: CGSize, compactLabels: Bool) -> some View {
        HStack(spacing: compactLabels ? 7 : 10) {
            HStack(spacing: 8) {
                Image(systemName: "doc.richtext")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(accent)

                Text(XiaoyaTextSanitizer.clean(context.title))
                    .font(XiaoyaType.rounded(XiaoyaType.cardTitle, weight: .bold))
                    .foregroundStyle(XiaoyaPalette.ink)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .frame(minWidth: 64, alignment: .leading)
            .frame(height: 34)
            .layoutPriority(1)
            .contentShape(Rectangle())
            .gesture(titleBarDragGesture(in: stage))
            .onTapGesture(count: 2) {
                toggleFullscreen(in: stage)
            }
            .help("拖动顶部移动窗口位置，双击切换全屏")

            if allowFullPreview, isBookPreviewMode, pdfFileURL != nil {
                Button {
                    withAnimation(XiaoyaMotion.panel) {
                        showThumbnails.toggle()
                    }
                } label: {
                    if compactLabels {
                        Image(systemName: "sidebar.left")
                    } else {
                        Label("缩略图", systemImage: "sidebar.left")
                    }
                }
                .buttonStyle(
                    XiaoyaGlassPillButtonStyle(
                        accent: showThumbnails ? accent : XiaoyaPalette.secondaryInk,
                        compact: true
                    )
                )
                .fixedSize(horizontal: true, vertical: false)
                .help("显示或隐藏页面缩略图")
                .xiaoyaPointerHover()
            }

            Color.clear
                .frame(minWidth: 16, maxWidth: .infinity)
                .frame(height: 34)
                .layoutPriority(-1)
                .contentShape(Rectangle())
                .gesture(titleBarDragGesture(in: stage))
                .onTapGesture(count: 2) {
                    toggleFullscreen(in: stage)
                }

            if allowFullPreview {
                if isBookPreviewMode {
                    layoutModeSegmentedControl
                        .fixedSize(horizontal: true, vertical: false)

                    if displayMode == .twoUp {
                        Button {
                            displaysAsBook.toggle()
                        } label: {
                            if compactLabels {
                                Image(systemName: displaysAsBook ? "book.closed.fill" : "book.closed")
                            } else {
                                Label("封面单页", systemImage: displaysAsBook ? "book.closed.fill" : "book.closed")
                            }
                        }
                        .buttonStyle(
                            XiaoyaGlassPillButtonStyle(
                                accent: displaysAsBook ? accent : XiaoyaPalette.secondaryInk,
                                compact: true
                            )
                        )
                        .fixedSize(horizontal: true, vertical: false)
                        .help("第 1 页是否单独作为封面显示（遇到跨页图错位时可切换）")
                        .xiaoyaPointerHover()
                    }

                    Button {
                        warmPaper.toggle()
                    } label: {
                        if compactLabels {
                            Image(systemName: warmPaper ? "sun.max.fill" : "sun.max")
                        } else {
                            Label("暖纸护眼", systemImage: warmPaper ? "sun.max.fill" : "sun.max")
                        }
                    }
                    .buttonStyle(
                        XiaoyaGlassPillButtonStyle(
                            accent: warmPaper ? XiaoyaPalette.statusAmber : XiaoyaPalette.secondaryInk,
                            compact: true
                        )
                    )
                    .fixedSize(horizontal: true, vertical: false)
                    .help("切换暖米黄护眼纸感滤层，减轻大屏白底眩光")
                    .xiaoyaPointerHover()
                } else {
                    HStack(spacing: 6) {
                        Button {
                            stepReferencePage(-1)
                        } label: {
                            Image(systemName: "chevron.left")
                        }
                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                        .disabled(!canStepReference(-1) || isLoading)
                        .keyboardShortcut(.leftArrow, modifiers: [])

                        Text(referencePageIndicatorText)
                            .font(XiaoyaType.mono(XiaoyaType.subhead, weight: .semibold))
                            .foregroundStyle(XiaoyaPalette.ink)
                            .frame(minWidth: 120)

                        Button {
                            stepReferencePage(1)
                        } label: {
                            Image(systemName: "chevron.right")
                        }
                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                        .disabled(!canStepReference(1) || isLoading)
                        .keyboardShortcut(.rightArrow, modifiers: [])
                    }
                    .fixedSize(horizontal: true, vertical: false)
                }

                XiaoyaHairlineDivider(vertical: true)
                    .frame(height: 20)

                HStack(spacing: 4) {
                    Button {
                        adjustZoom(by: -0.25)
                    } label: {
                        Image(systemName: "minus.magnifyingglass")
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                    .xiaoyaPointerHover()

                    Button(zoomMultiplier == nil ? "适应" : "\(Int((zoomMultiplier ?? 1.0) * 100))%") {
                        zoomMultiplier = nil
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                    .frame(minWidth: 54)
                    .xiaoyaPointerHover()

                    Button {
                        adjustZoom(by: 0.25)
                    } label: {
                        Image(systemName: "plus.magnifyingglass")
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                    .xiaoyaPointerHover()
                }
                .fixedSize(horizontal: true, vertical: false)
            }

            Button {
                toggleFullscreen(in: stage)
            } label: {
                if compactLabels {
                    Image(systemName: isFullscreen ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                } else {
                    Label(
                        isFullscreen ? "退出全屏" : "全屏阅读",
                        systemImage: isFullscreen ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right"
                    )
                }
            }
            .buttonStyle(XiaoyaGlassPillButtonStyle(accent: accent, compact: true))
            .fixedSize(horizontal: true, vertical: false)
            .help(isFullscreen ? "退出全屏（窗口模式支持拖动和缩放）" : "全屏阅读")
            .xiaoyaPointerHover()

            Button {
                onClose()
            } label: {
                if compactLabels {
                    Image(systemName: "xmark")
                } else {
                    Label("关闭", systemImage: "xmark")
                }
            }
            .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
            .fixedSize(horizontal: true, vertical: false)
            .help("关闭阅读窗口")
            .xiaoyaPointerHover()
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .fixedSize(horizontal: false, vertical: true)
        .background(
            XiaoyaPalette.cardSurface
                .contentShape(Rectangle())
                .gesture(titleBarDragGesture(in: stage))
                .onTapGesture(count: 2) {
                    toggleFullscreen(in: stage)
                }
        )
    }

    private var layoutModeSegmentedControl: some View {
        HStack(spacing: 3) {
            ForEach(LearningPDFDisplayMode.allCases) { mode in
                let selected = displayMode == mode
                Button {
                    displayMode = mode
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: mode.systemImage)
                            .font(.system(size: 13, weight: .semibold))
                        Text(mode.shortLabel)
                            .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: selected ? .bold : .medium))
                    }
                    .foregroundStyle(selected ? Color.white : XiaoyaPalette.ink)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 6)
                    .background(selected ? accent : Color.clear, in: Capsule())
                }
                .buttonStyle(.plain)
                .xiaoyaPointerHover()
            }
        }
        .padding(3)
        .background(XiaoyaPalette.subtleSurface, in: Capsule())
        .overlay(Capsule().stroke(XiaoyaPalette.hairline, lineWidth: 1))
    }

    // MARK: - Main Reader Stage with Floating Left/Right Page-Turn Zones & Toast

    @ViewBuilder
    private var readerBody: some View {
        if !allowFullPreview {
            VStack(spacing: 12) {
                Image(systemName: "book.closed")
                    .font(.system(size: 32))
                    .foregroundStyle(XiaoyaPalette.statusAmber)
                Text("家长已将本书设为「纸书阅读」")
                    .font(XiaoyaType.rounded(XiaoyaType.cardTitle, weight: .bold))
                    .foregroundStyle(XiaoyaPalette.ink)
                Text("请直接使用纸质书阅读；完成阅读做巩固回顾时，仍可按题回看对应原页。")
                    .font(XiaoyaType.system(XiaoyaType.body))
                    .foregroundStyle(XiaoyaPalette.secondaryInk)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let loadError {
            VStack(spacing: 12) {
                Image(systemName: errorIs409 ? "book.pages" : "exclamationmark.triangle.fill")
                    .font(.system(size: 28))
                    .foregroundStyle(errorIs409 ? XiaoyaPalette.statusAmber : XiaoyaPalette.statusCoral)
                Text(errorIs409 ? "PDF 已换版，请对照纸书原页" : "原书加载失败")
                    .font(XiaoyaType.rounded(XiaoyaType.cardTitle, weight: .bold))
                Text(XiaoyaTextSanitizer.clean(loadError))
                    .font(XiaoyaType.system(XiaoyaType.body))
                    .foregroundStyle(XiaoyaPalette.secondaryInk)
                if !errorIs409 {
                    Button("重试加载") {
                        Task { await loadActiveContent() }
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                    .xiaoyaPointerHover()
                }
            }
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if isBookPreviewMode {
            if let pdfFileURL {
                ZStack {
                    LearningNativePDFDocumentView(
                        fileURL: pdfFileURL,
                        initialPage: initialTargetPage,
                        displayMode: displayMode,
                        displaysAsBook: displaysAsBook,
                        warmPaper: warmPaper,
                        zoomMultiplier: zoomMultiplier,
                        showThumbnails: showThumbnails,
                        enableKeyboardShortcuts: true,
                        navigationCommand: navCommand,
                        currentPage: $currentPage,
                        actualPageCount: $actualPageCount,
                        onZoomDelta: { delta in adjustZoom(by: delta) },
                        onZoomReset: { zoomMultiplier = nil }
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                    floatingEdgeTurnOverlays

                    if showPageTurnToast {
                        VStack {
                            Spacer()
                            Text(
                                displayMode.formattedPageIndicator(
                                    currentPage: currentPage,
                                    totalPages: totalPages,
                                    displaysAsBook: displaysAsBook
                                )
                            )
                            .font(XiaoyaType.mono(XiaoyaType.subhead, weight: .bold))
                            .foregroundStyle(XiaoyaPalette.ink)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 8)
                            .background(.ultraThinMaterial, in: Capsule())
                            .overlay(Capsule().stroke(XiaoyaPalette.strongHairline, lineWidth: 1))
                            .shadow(color: Color.black.opacity(0.10), radius: 10, y: 3)
                            .padding(.bottom, 18)
                        }
                        .allowsHitTesting(false)
                        .transition(.opacity.combined(with: .scale(scale: 0.96)))
                    }
                }
            } else {
                LearningPDFDownloadProgressCard(
                    receivedBytes: downloadReceivedBytes,
                    expectedBytes: downloadExpectedBytes,
                    accent: accent
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        } else if let refPageData {
            ZStack {
                LearningPDFSinglePageView(data: refPageData, zoomMultiplier: zoomMultiplier)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(isFullscreen ? 8 : 14)

                if totalPages > 1 {
                    floatingReferenceEdgeOverlays
                }
            }
        } else {
            ProgressView("正在加载原书页面…")
                .font(XiaoyaType.system(XiaoyaType.body))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    /// Translucent left/right floating page-turn hit zones over the canvas edges.
    /// Keeps a trailing inset on the right so the native vertical scrollbar stays unobstructed.
    private var floatingEdgeTurnOverlays: some View {
        let canPrev = displayMode.canStepPrevious(from: currentPage, displaysAsBook: displaysAsBook)
        let canNext = displayMode.canStepNext(from: currentPage, totalPages: totalPages, displaysAsBook: displaysAsBook)

        return HStack(spacing: 0) {
            if canPrev {
                edgeTurnZone(
                    systemImage: "chevron.left",
                    helpText: "上一页（← / 向上滚动）",
                    isHovered: $hoverLeftEdge
                ) {
                    navCommand = LearningPDFNavigationCommand(action: .stepPrevious)
                }
                .padding(.leading, showThumbnails ? 168 : 12)
            }

            Spacer(minLength: 0)

            if canNext {
                edgeTurnZone(
                    systemImage: "chevron.right",
                    helpText: "下一页（→ / 空格 / 向下滚动）",
                    isHovered: $hoverRightEdge
                ) {
                    navCommand = LearningPDFNavigationCommand(action: .stepNext)
                }
                .padding(.trailing, displayMode == .continuous ? 22 : 12)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var floatingReferenceEdgeOverlays: some View {
        HStack(spacing: 0) {
            if canStepReference(-1) {
                edgeTurnZone(
                    systemImage: "chevron.left",
                    helpText: "上一原页",
                    isHovered: $hoverLeftEdge
                ) {
                    stepReferencePage(-1)
                }
                .padding(.leading, 12)
            }
            Spacer(minLength: 0)
            if canStepReference(1) {
                edgeTurnZone(
                    systemImage: "chevron.right",
                    helpText: "下一原页",
                    isHovered: $hoverRightEdge
                ) {
                    stepReferencePage(1)
                }
                .padding(.trailing, 12)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func edgeTurnZone(
        systemImage: String,
        helpText: String,
        isHovered: Binding<Bool>,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            ZStack {
                Color.clear
                    .frame(width: 68)
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())

                Circle()
                    .fill(.ultraThinMaterial)
                    .frame(width: 48, height: 48)
                    .overlay(
                        Circle()
                            .stroke(
                                isHovered.wrappedValue ? accent.opacity(0.45) : XiaoyaPalette.strongHairline,
                                lineWidth: 1.2
                            )
                    )
                    .shadow(color: Color.black.opacity(isHovered.wrappedValue ? 0.16 : 0.08), radius: 10, y: 3)
                    .overlay {
                        Image(systemName: systemImage)
                            .font(.system(size: 19, weight: .bold))
                            .foregroundStyle(isHovered.wrappedValue ? accent : XiaoyaPalette.ink)
                    }
                    .scaleEffect(isHovered.wrappedValue ? 1.06 : 1.0)
                    .opacity(isHovered.wrappedValue ? 0.98 : 0.34)
                    .animation(XiaoyaMotion.micro, value: isHovered.wrappedValue)
            }
        }
        .buttonStyle(.plain)
        .help(helpText)
        .onHover { inside in
            isHovered.wrappedValue = inside
        }
        .xiaoyaPointerHover()
    }

    // MARK: - Bottom Page Scrubber Bar

    private var bottomScrubberBar: some View {
        let shownPage = isScrubbing ? max(1, min(totalPages, Int(scrubPage.rounded()))) : currentPage
        let canPrev = displayMode.canStepPrevious(from: currentPage, displaysAsBook: displaysAsBook)
        let canNext = displayMode.canStepNext(from: currentPage, totalPages: totalPages, displaysAsBook: displaysAsBook)

        return HStack(spacing: 14) {
            Text(
                displayMode.formattedPageIndicator(
                    currentPage: shownPage,
                    totalPages: totalPages,
                    displaysAsBook: displaysAsBook
                )
            )
            .font(XiaoyaType.mono(XiaoyaType.subhead, weight: .bold))
            .foregroundStyle(XiaoyaPalette.ink)
            .frame(minWidth: 168, alignment: .leading)

            Button {
                navCommand = LearningPDFNavigationCommand(action: .firstPage)
            } label: {
                Image(systemName: "backward.end")
                    .font(.system(size: 13, weight: .semibold))
            }
            .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
            .disabled(!canPrev)
            .help("回到封面 / 第 1 页（Home）")
            .xiaoyaPointerHover(enabled: canPrev)

            Slider(
                value: $scrubPage,
                in: 1...Double(max(2, totalPages)),
                step: 1
            ) { editing in
                isScrubbing = editing
                if !editing {
                    let target = max(1, min(totalPages, Int(scrubPage.rounded())))
                    navCommand = LearningPDFNavigationCommand(action: .goToPage(target))
                }
            }
            .tint(accent)
            .onChange(of: scrubPage) { _, newValue in
                guard isScrubbing else { return }
                let target = max(1, min(totalPages, Int(newValue.rounded())))
                if target != currentPage {
                    navCommand = LearningPDFNavigationCommand(action: .goToPage(target))
                }
            }

            Button {
                navCommand = LearningPDFNavigationCommand(action: .lastPage)
            } label: {
                Image(systemName: "forward.end")
                    .font(.system(size: 13, weight: .semibold))
            }
            .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
            .disabled(!canNext)
            .help("跳到末页（End）")
            .xiaoyaPointerHover(enabled: canNext)

            Text("滚轮 / 两侧点按 / 空格翻页")
                .font(XiaoyaType.system(XiaoyaType.caption))
                .foregroundStyle(XiaoyaPalette.secondaryInk)
                .lineLimit(1)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
        .background(XiaoyaPalette.cardSurface)
    }

    // MARK: - Helpers & Loading

    private func flashPageTurnToast() {
        toastHideTask?.cancel()
        withAnimation(XiaoyaMotion.micro) {
            showPageTurnToast = true
        }
        toastHideTask = Task {
            try? await Task.sleep(nanoseconds: 1_050_000_000)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                withAnimation(XiaoyaMotion.ambient) {
                    showPageTurnToast = false
                }
            }
        }
    }

    private func adjustZoom(by delta: CGFloat) {
        let base = zoomMultiplier ?? 1.0
        let next = ((base + delta) * 100).rounded() / 100
        if abs(next - 1.0) < 0.05 {
            zoomMultiplier = nil
        } else {
            zoomMultiplier = max(0.5, min(2.75, next))
        }
    }

    private var referencePageIndicatorText: String {
        guard case .questionReference(_, let q, _) = context.mode else { return "" }
        if let pages = q.sourcePages, refPageIndex < pages.count {
            let sp = pages[refPageIndex]
            return pages.count > 1
                ? "纸书 P\(sp.printed)（\(refPageIndex + 1)/\(pages.count)）"
                : "纸书第 \(sp.printed) 页"
        }
        return "纸书第 \(q.pageStart) 页"
    }

    private func canStepReference(_ delta: Int) -> Bool {
        guard case .questionReference(_, let q, _) = context.mode else { return false }
        let count = q.sourcePages?.count ?? 0
        let next = refPageIndex + delta
        return count > 1 && next >= 0 && next < count
    }

    private func stepReferencePage(_ delta: Int) {
        guard canStepReference(delta) else { return }
        refPageIndex += delta
    }

    private func loadActiveContent() async {
        guard allowFullPreview else { return }
        isLoading = true
        loadError = nil
        errorIs409 = false
        defer { isLoading = false }

        switch context.mode {
        case .bookPreview(let bookId, let summary, _, _):
            downloadReceivedBytes = 0
            downloadExpectedBytes = Int64(summary.byteSize)
            hasCompletedInitialLoad = false
            do {
                let loadedURL = try await controller.loadBookPDFFile(
                    bookId: bookId,
                    revision: summary.revision
                ) { written, expected in
                    Task { @MainActor in
                        downloadReceivedBytes = written
                        if expected > 0 {
                            downloadExpectedBytes = expected
                        }
                    }
                }
                guard !Task.isCancelled else { return }
                pdfFileURL = loadedURL
                // Slight delay before enabling turn toast so initial page-restore jump doesn't flash toast.
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 350_000_000)
                    hasCompletedInitialLoad = true
                }
            } catch is CancellationError {
                return
            } catch let pairErr as PlatformPairingError {
                guard !Task.isCancelled else { return }
                if case .rejected(let code, let msg) = pairErr, code == "READING_PDF_REVISION_MISMATCH" {
                    errorIs409 = true
                    loadError = msg
                } else {
                    loadError = pairErr.localizedDescription
                }
            } catch {
                guard !Task.isCancelled else { return }
                loadError = LearningResourcesController.describe(error)
            }

        case .learningFile(let file, _):
            downloadReceivedBytes = 0
            downloadExpectedBytes = Int64(file.byteSize)
            hasCompletedInitialLoad = false
            do {
                let loadedURL = try await controller.loadLearningFilePDF(file: file) { written, expected in
                    Task { @MainActor in
                        downloadReceivedBytes = written
                        if expected > 0 {
                            downloadExpectedBytes = expected
                        }
                    }
                }
                guard !Task.isCancelled else { return }
                pdfFileURL = loadedURL
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 350_000_000)
                    hasCompletedInitialLoad = true
                }
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled else { return }
                loadError = LearningResourcesController.describe(error)
            }

        case .questionReference(let logId, let q, let rev):
            guard let pages = q.sourcePages, refPageIndex < pages.count, let rev else {
                errorIs409 = true
                loadError = "该记录未绑定原书 PDF，请直接对照纸书第 \(q.pageStart) 页查看。"
                return
            }
            let target = pages[refPageIndex]
            do {
                let data = try await controller.loadQuestionPDFPage(
                    logId: logId, questionId: q.id, revision: rev, pdfPage: target.pdf
                )
                guard !Task.isCancelled else { return }
                refPageData = data
            } catch is CancellationError {
                return
            } catch let pairErr as PlatformPairingError {
                guard !Task.isCancelled else { return }
                if case .rejected(let code, let msg) = pairErr, code == "READING_PDF_REVISION_MISMATCH" {
                    errorIs409 = true
                    loadError = msg
                } else {
                    loadError = pairErr.localizedDescription
                }
            } catch {
                guard !Task.isCancelled else { return }
                loadError = error.localizedDescription
            }
        }
    }
}

// MARK: - Dedicated 100% Full-Window Theater Video Overlay

struct LearningImmersiveVideoOverlay: View {
    @ObservedObject var controller: LearningResourcesController
    @ObservedObject var mediaPlayer: ChineseReadingMediaPlayerModel
    let context: LearningFullscreenVideoContext
    let accent: Color
    let onSelectPart: (PlatformLessonPart) -> Void
    let onSelectPlaylistItem: (PlatformResourceUnit) -> Void
    let onClose: () -> Void

    @State private var activePartId: String?

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            VStack(spacing: 0) {
                HStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(XiaoyaTextSanitizer.clean(context.title))
                            .font(XiaoyaType.rounded(XiaoyaType.cardTitle, weight: .bold))
                            .foregroundStyle(Color.white)
                            .lineLimit(1)
                        if !context.subtitle.isEmpty {
                            Text(XiaoyaTextSanitizer.clean(context.subtitle))
                                .font(XiaoyaType.system(XiaoyaType.caption))
                                .foregroundStyle(Color.white.opacity(0.76))
                                .lineLimit(1)
                        }
                    }
                    Spacer()
                    Text(formatTheaterDuration(mediaPlayer.currentTime) + " / " + formatTheaterDuration(mediaPlayer.duration > 0 ? mediaPlayer.duration : Double(context.durationSeconds)))
                        .font(XiaoyaType.mono(XiaoyaType.subhead, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.82))

                    Button {
                        onClose()
                    } label: {
                        Label("退出全屏", systemImage: "arrow.down.right.and.arrow.up.left")
                            .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .semibold))
                            .foregroundStyle(Color.white)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(Color.white.opacity(0.16), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .xiaoyaPointerHover()
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 14)
                .background(Color.black.opacity(0.72))

                if let player = mediaPlayer.player {
                    XiaoyaNativeVideoPlayerView(player: player)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ProgressView("正在加载视频…")
                        .tint(.white)
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }

                if !context.lessonParts.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            ForEach(context.lessonParts) { part in
                                let selected = activePartId == part.id
                                Button {
                                    activePartId = part.id
                                    onSelectPart(part)
                                } label: {
                                    HStack(spacing: 6) {
                                        Text(part.typeDisplayName)
                                            .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                                            .foregroundStyle(selected ? Color.white : Color.white.opacity(0.85))
                                        Text(part.pageRangeText)
                                            .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .bold))
                                            .foregroundStyle(Color.white)
                                        if part.timeOffsetSeconds > 0 {
                                            Text(formatTheaterDuration(Double(part.timeOffsetSeconds)))
                                                .font(XiaoyaType.mono(XiaoyaType.caption))
                                                .foregroundStyle(Color.white.opacity(0.72))
                                        }
                                    }
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 8)
                                    .background(selected ? accent : Color.white.opacity(0.14), in: Capsule())
                                }
                                .buttonStyle(.plain)
                                .xiaoyaPointerHover()
                            }
                        }
                        .padding(.horizontal, 24)
                        .padding(.vertical, 12)
                    }
                    .background(Color.black.opacity(0.76))
                } else if context.mediaPlaylist.count > 1 {
                    let items = context.mediaPlaylist
                    let curIdx = items.firstIndex(where: { $0.id == context.activeMediaItemId }) ?? 0
                    HStack(spacing: 14) {
                        Button {
                            if curIdx > 0 { onSelectPlaylistItem(items[curIdx - 1]) }
                        } label: {
                            Label("上一集", systemImage: "chevron.left")
                                .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .semibold))
                                .foregroundStyle(curIdx > 0 ? Color.white : Color.white.opacity(0.35))
                                .padding(.horizontal, 14)
                                .padding(.vertical, 7)
                                .background(Color.white.opacity(0.14), in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .disabled(curIdx <= 0)
                        .xiaoyaPointerHover(enabled: curIdx > 0)

                        Text("第 \(curIdx + 1) / \(items.count) 集")
                            .font(XiaoyaType.mono(XiaoyaType.subhead, weight: .semibold))
                            .foregroundStyle(Color.white.opacity(0.85))

                        Button {
                            if curIdx + 1 < items.count { onSelectPlaylistItem(items[curIdx + 1]) }
                        } label: {
                            Label("下一集", systemImage: "chevron.right")
                                .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .semibold))
                                .foregroundStyle(curIdx + 1 < items.count ? Color.white : Color.white.opacity(0.35))
                                .padding(.horizontal, 14)
                                .padding(.vertical, 7)
                                .background(Color.white.opacity(0.14), in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .disabled(curIdx + 1 >= items.count)
                        .xiaoyaPointerHover(enabled: curIdx + 1 < items.count)

                        Spacer()
                    }
                    .padding(.horizontal, 24)
                    .padding(.vertical, 12)
                    .background(Color.black.opacity(0.76))
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .ignoresSafeArea()
        .onExitCommand {
            onClose()
        }
    }

    private func formatTheaterDuration(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.rounded()))
        return String(format: "%02d:%02d", total / 60, total % 60)
    }
}

// MARK: - Paper Reading Two-Step Manual Closure Stage

struct NativePaperReadingStageView: View {
    @ObservedObject var controller: LearningResourcesController
    @ObservedObject var mediaPlayer: ChineseReadingMediaPlayerModel
    let accent: Color

    @State private var showBookmarkEditor = false
    @State private var activePartId: String?

    var body: some View {
        if let ctx = controller.stage {
            VStack(spacing: 0) {
                stageHeader(ctx)
                XiaoyaHairlineDivider()

                switch ctx.phase {
                case .reading:
                    readingPhase(ctx)
                case .confirmPages:
                    confirmPagesPhase(ctx)
                case .review:
                    reviewPhase(ctx)
                }
            }
        }
    }

    private func stageHeader(_ ctx: PaperReadingStageContext) -> some View {
        HStack(spacing: 12) {
            Button {
                if ctx.phase == .confirmPages {
                    controller.backToReadingStage()
                } else {
                    controller.exitStage()
                }
            } label: {
                Label(ctx.phase == .confirmPages ? "返回伴读" : "返回列表", systemImage: "chevron.left")
            }
            .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
            .xiaoyaPointerHover()

            VStack(alignment: .leading, spacing: 2) {
                Text("《\(XiaoyaTextSanitizer.clean(ctx.book.title))》" + (ctx.lesson.map { " · 第 \($0.lessonNo ?? $0.itemNo) 讲" } ?? ""))
                    .font(XiaoyaType.rounded(XiaoyaType.cardTitle, weight: .bold))
                    .foregroundStyle(XiaoyaPalette.ink)
                Text(ctx.isFreeReading ? "自由翻读 · 随时记录今天的阅读页数" : "今日伴读 · 读完纸书后勾页做小回顾")
                    .font(XiaoyaType.system(XiaoyaType.caption))
                    .foregroundStyle(XiaoyaPalette.secondaryInk)
            }

            Spacer()

            HStack(spacing: 8) {
                stepBadge("1. 读纸书", active: ctx.phase == .reading, done: ctx.phase != .reading)
                stepBadge("2. 勾实读页", active: ctx.phase == .confirmPages, done: ctx.phase == .review)
                stepBadge("3. 巩固回顾", active: ctx.phase == .review, done: ctx.lastReviewResult != nil)
            }

            if ctx.phase == .reading, let pdf = ctx.book.originalPDF {
                Button {
                    controller.openBookPDFReader(
                        bookId: ctx.book.id,
                        title: "《\(ctx.book.title)》原书 PDF",
                        pdfSummary: pdf,
                        allowFullPreview: ctx.book.allowFullPreview
                    )
                } label: {
                    Label("翻看原书 PDF", systemImage: "doc.richtext")
                }
                .buttonStyle(XiaoyaGlassPillButtonStyle(accent: accent, compact: true))
                .xiaoyaPointerHover()
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .background(XiaoyaPalette.cardSurface)
    }

    private func stepBadge(_ title: String, active: Bool, done: Bool) -> some View {
        HStack(spacing: 5) {
            if done {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 13))
                    .foregroundStyle(accent)
            }
            Text(title)
                .font(XiaoyaType.rounded(XiaoyaType.caption, weight: active ? .bold : .medium))
                .foregroundStyle(active ? accent : XiaoyaPalette.secondaryInk)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(active ? accent.opacity(0.11) : XiaoyaPalette.subtleSurface, in: Capsule())
    }

    // MARK: Phase 1 — Guided / Paper Reading Stage (Big Video + Horizontal Parts Rail)

    private func readingPhase(_ ctx: PaperReadingStageContext) -> some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 12) {
                lessonMediaSection(ctx)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                lessonPartsHorizontalRail(ctx)
            }
            .padding(.horizontal, 18)
            .padding(.top, 14)
            .padding(.bottom, 12)
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            // Sticky bottom action bar keeping primary CTA above the fold
            XiaoyaHairlineDivider()
            HStack(spacing: 12) {
                if let bm = ctx.activeBookmark {
                    HStack(spacing: 6) {
                        Circle().fill(XiaoyaPalette.statusAmber).frame(width: 8, height: 8)
                        Text("上次停读：第 \(bm.page) 页" + (bm.note.isEmpty ? "" : "（\(XiaoyaTextSanitizer.clean(bm.note))）"))
                            .font(XiaoyaType.system(XiaoyaType.subhead, weight: .medium))
                            .foregroundStyle(XiaoyaPalette.ink)
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(XiaoyaPalette.statusAmber.opacity(0.10), in: Capsule())
                } else {
                    Label("边看伴读边读纸书，读完后点右侧「结束阅读」记录页数", systemImage: "book.closed")
                        .font(XiaoyaType.system(XiaoyaType.subhead))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                }
                Spacer()
                Button {
                    controller.proceedToConfirmPages()
                } label: {
                    Label("结束阅读", systemImage: "checkmark.circle")
                        .font(XiaoyaType.rounded(XiaoyaType.body, weight: .bold))
                }
                .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent))
                .xiaoyaPointerHover()
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .background(XiaoyaPalette.cardSurface)
        }
    }

    @ViewBuilder
    private func lessonMediaSection(_ ctx: PaperReadingStageContext) -> some View {
        let videoInfo = ctx.lesson?.video
        let audioInfo = ctx.lesson?.audio
        if let media = (videoInfo?.available == true ? videoInfo : (audioInfo?.available == true ? audioInfo : nil)),
           let rawURL = media.url {
            let isVideo = videoInfo?.available == true
            VStack(alignment: .leading, spacing: 8) {
                if isVideo {
                    ZStack(alignment: .topLeading) {
                        // Strict single-AVPlayerView ownership: unmount inline AVPlayerView while fullscreen theater owns the player.
                        if controller.fullscreenVideo != nil {
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(Color.black.opacity(0.92))
                                .frame(maxWidth: .infinity, minHeight: 340, maxHeight: .infinity)
                                .overlay {
                                    Label("全屏影院播放中", systemImage: "tv")
                                        .font(XiaoyaType.rounded(XiaoyaType.body, weight: .semibold))
                                        .foregroundStyle(Color.white.opacity(0.75))
                                }
                        } else if let player = mediaPlayer.player {
                            XiaoyaNativeVideoPlayerView(player: player)
                                .frame(maxWidth: .infinity, minHeight: 340, maxHeight: .infinity)
                                .background(Color.black)
                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        } else {
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(Color.black.opacity(0.88))
                                .frame(maxWidth: .infinity, minHeight: 340, maxHeight: .infinity)
                                .overlay {
                                    ProgressView("正在准备伴读视频…")
                                        .tint(.white)
                                        .foregroundStyle(.white)
                                }
                        }

                        HStack(spacing: 8) {
                            Text(formatDuration(mediaPlayer.currentTime) + " / " + formatDuration(mediaPlayer.duration > 0 ? mediaPlayer.duration : Double(ctx.lesson?.durationSeconds ?? 0)))
                                .font(XiaoyaType.mono(XiaoyaType.caption, weight: .semibold))
                                .foregroundStyle(Color.white.opacity(0.92))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(Color.black.opacity(0.56), in: Capsule())

                            Button {
                                let lessonTitle = ctx.lesson.map { "第 \($0.lessonNo ?? $0.itemNo) 讲 · \($0.title)" } ?? ""
                                controller.fullscreenVideo = LearningFullscreenVideoContext(
                                    title: "《\(ctx.book.title)》\(lessonTitle)",
                                    subtitle: media.filename ?? "",
                                    mediaPath: rawURL,
                                    durationSeconds: ctx.lesson?.durationSeconds ?? 0,
                                    lessonParts: ctx.lesson?.parts ?? [],
                                    targetPartIds: Set(ctx.schedule?.targetPartIds ?? []),
                                    mediaPlaylist: [],
                                    activeMediaItemId: nil
                                )
                            } label: {
                                Label("全屏播放", systemImage: "arrow.up.left.and.arrow.down.right")
                                    .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                                    .foregroundStyle(Color.white)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background(Color.black.opacity(0.62), in: Capsule())
                                    .overlay(Capsule().stroke(Color.white.opacity(0.24), lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                            .xiaoyaPointerHover()
                        }
                        .padding(12)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    HStack(spacing: 12) {
                        Button {
                            controller.loadAndToggleMedia(path: rawURL, isVideo: false)
                        } label: {
                            Label(mediaPlayer.isPlaying ? "暂停伴读音频" : "播放伴读音频", systemImage: mediaPlayer.isPlaying ? "pause.fill" : "play.fill")
                        }
                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, emphasized: true, compact: true))
                        .xiaoyaPointerHover()

                        Text(formatDuration(mediaPlayer.currentTime) + " / " + formatDuration(mediaPlayer.duration > 0 ? mediaPlayer.duration : Double(ctx.lesson?.durationSeconds ?? 0)))
                            .font(XiaoyaType.mono(XiaoyaType.subhead, weight: .medium))
                            .foregroundStyle(XiaoyaPalette.secondaryInk)
                        Spacer()
                        if let name = media.filename {
                            Text(XiaoyaTextSanitizer.clean(name))
                                .font(XiaoyaType.system(XiaoyaType.caption))
                                .foregroundStyle(XiaoyaPalette.secondaryInk)
                        }
                    }
                    .padding(16)
                    .background(XiaoyaPalette.cardSurface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(XiaoyaPalette.hairline, lineWidth: 1))
                }

                if let mediaErr = mediaPlayer.errorMessage {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(XiaoyaPalette.statusCoral)
                        Text(XiaoyaTextSanitizer.clean(mediaErr))
                            .font(XiaoyaType.system(XiaoyaType.caption))
                            .foregroundStyle(XiaoyaPalette.statusCoral)
                    }
                }
            }
            .onAppear {
                controller.preloadMedia(path: rawURL)
            }
        } else {
            VStack(spacing: 10) {
                Image(systemName: "book.pages")
                    .font(.system(size: 28, weight: .regular))
                    .foregroundStyle(accent)
                Text("当前讲次未绑定伴读视频")
                    .font(XiaoyaType.rounded(XiaoyaType.sectionTitle, weight: .bold))
                    .foregroundStyle(XiaoyaPalette.ink)
                Text("可以直接对照纸质书阅读，读完后点右下角「结束阅读」记录页数。")
                    .font(XiaoyaType.system(XiaoyaType.body))
                    .foregroundStyle(XiaoyaPalette.secondaryInk)
            }
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(XiaoyaPalette.cardSurface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(XiaoyaPalette.hairline, lineWidth: 1))
        }
    }

    @ViewBuilder
    private func lessonPartsHorizontalRail(_ ctx: PaperReadingStageContext) -> some View {
        if let lesson = ctx.lesson, !lesson.parts.isEmpty {
            let mediaURL = (lesson.video?.available == true ? lesson.video?.url : lesson.audio?.url)
            let isVideo = lesson.video?.available == true
            let activePart = lesson.parts.first(where: { $0.id == activePartId }) ?? lesson.parts.first

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    Text("页段跳转（共 \(lesson.parts.count) 段，点击即跳时间点）")
                        .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .bold))
                        .foregroundStyle(XiaoyaPalette.ink)
                    if let activePart, !activePart.hint.isEmpty {
                        Text("·  \(XiaoyaTextSanitizer.clean(activePart.hint))")
                            .font(XiaoyaType.system(XiaoyaType.caption))
                            .foregroundStyle(XiaoyaPalette.secondaryInk)
                            .lineLimit(1)
                    }
                    Spacer()
                }

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(lesson.parts) { part in
                            let isTargeted = ctx.schedule?.targetPartIds.contains(part.id) == true
                            let isSelected = activePartId == part.id
                            Button {
                                activePartId = part.id
                                if let mediaURL {
                                    controller.seekAndPlayMedia(path: mediaURL, to: Double(part.timeOffsetSeconds), isVideo: isVideo)
                                } else if part.timeOffsetSeconds > 0 {
                                    controller.mediaPlayer.seek(to: Double(part.timeOffsetSeconds))
                                }
                            } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    HStack(spacing: 6) {
                                        Text(part.typeDisplayName)
                                            .font(XiaoyaType.rounded(XiaoyaType.floor, weight: .semibold))
                                            .foregroundStyle(isSelected ? Color.white : (isTargeted ? accent : XiaoyaPalette.secondaryInk))
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 2)
                                            .background(isSelected ? accent : (isTargeted ? accent : XiaoyaPalette.secondaryInk).opacity(0.11), in: Capsule())

                                        Text(part.pageRangeText)
                                            .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .bold))
                                            .foregroundStyle(XiaoyaPalette.ink)

                                        Spacer(minLength: 4)

                                        if part.timeOffsetSeconds > 0 {
                                            Text(formatDuration(Double(part.timeOffsetSeconds)))
                                                .font(XiaoyaType.mono(XiaoyaType.floor, weight: .medium))
                                                .foregroundStyle(isSelected ? accent : XiaoyaPalette.tertiaryInk)
                                        }
                                    }

                                    if !part.hint.isEmpty {
                                        Text(XiaoyaTextSanitizer.clean(part.hint))
                                            .font(XiaoyaType.system(XiaoyaType.caption))
                                            .foregroundStyle(XiaoyaPalette.secondaryInk)
                                            .lineLimit(2)
                                            .multilineTextAlignment(.leading)
                                    }
                                }
                                .padding(11)
                                .frame(width: 244, height: 84, alignment: .topLeading)
                                .background(isSelected ? accent.opacity(0.10) : XiaoyaPalette.cardSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .stroke(isSelected ? accent.opacity(0.55) : (isTargeted ? accent.opacity(0.24) : XiaoyaPalette.hairline), lineWidth: isSelected ? 1.4 : 1)
                                )
                            }
                            .buttonStyle(.plain)
                            .xiaoyaPointerHover()
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
    }

    // MARK: Phase 2 — Step 1 Manual Whole-Page Confirmation & Optional Half-Page Bookmark

    private func confirmPagesPhase(_ ctx: PaperReadingStageContext) -> some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("今天读完了哪几页？")
                            .font(XiaoyaType.rounded(XiaoyaType.pageTitle, weight: .bold))
                            .foregroundStyle(XiaoyaPalette.ink)
                        Text("已经帮你预选了本讲建议页，可以按实际读完的整页自由增减。")
                            .font(XiaoyaType.system(XiaoyaType.body))
                            .foregroundStyle(XiaoyaPalette.secondaryInk)
                    }

                    HStack(spacing: 10) {
                        statPill("本次选页", "\(ctx.selectedPages.count) 页")
                        statPill("新读页数", "+\(ctx.newCoverageCount) 页")
                        if ctx.repeatCount > 0 {
                            statPill("重读", "\(ctx.repeatCount) 页")
                        }
                        Spacer()
                        if !ctx.suggestedPages.isEmpty {
                            Button("选本讲建议页") {
                                controller.stage?.selectedPages = ctx.suggestedPages
                            }
                            .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                            .xiaoyaPointerHover()
                        }
                        Button("选全部未读") {
                            let unread = Set(ctx.pageBounds).subtracting(ctx.coveredPages)
                            if !unread.isEmpty {
                                controller.stage?.selectedPages = unread
                            }
                        }
                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                        .xiaoyaPointerHover()
                        Button("清空") {
                            controller.stage?.selectedPages = []
                        }
                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                        .disabled(ctx.selectedPages.isEmpty)
                        .xiaoyaPointerHover(enabled: !ctx.selectedPages.isEmpty)
                    }

                    let columns = Array(repeating: GridItem(.adaptive(minimum: 68, maximum: 84), spacing: 8), count: 1)
                    LazyVGrid(columns: columns, spacing: 8) {
                        ForEach(Array(ctx.pageBounds), id: \.self) { page in
                            let selected = ctx.selectedPages.contains(page)
                            let wasCovered = ctx.coveredPages.contains(page)
                            let isBm = ctx.activeBookmark?.page == page
                            Button {
                                var next = ctx.selectedPages
                                if next.contains(page) { next.remove(page) } else { next.insert(page) }
                                controller.stage?.selectedPages = next
                            } label: {
                                VStack(spacing: 2) {
                                    Text("\(page)")
                                        .font(XiaoyaType.rounded(XiaoyaType.body, weight: .bold))
                                    Text(selected ? (wasCovered ? "重读" : "新增") : (isBm ? "书签" : (wasCovered ? "已读" : "未读")))
                                        .font(XiaoyaType.system(XiaoyaType.floor, weight: .medium))
                                }
                                .frame(maxWidth: .infinity, minHeight: 54)
                                .foregroundStyle(selected ? Color.white : XiaoyaPalette.ink)
                                .background(
                                    selected ? accent : (wasCovered ? accent.opacity(0.08) : XiaoyaPalette.cardSurface),
                                    in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .stroke(isBm ? XiaoyaPalette.statusAmber : (selected ? accent : XiaoyaPalette.strongHairline), lineWidth: isBm ? 1.5 : 1)
                                )
                            }
                            .buttonStyle(.plain)
                            .xiaoyaPointerHover()
                        }
                    }

                    if let bm = ctx.activeBookmark, ctx.selectedPages.contains(bm.page) {
                        Label("已勾选第 \(bm.page) 页整页，确认后将自动消除「上次停读：第 \(bm.page) 页」书签。", systemImage: "checkmark.circle.fill")
                            .font(XiaoyaType.system(XiaoyaType.subhead, weight: .medium))
                            .foregroundStyle(accent)
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Button {
                            withAnimation(XiaoyaMotion.panel) {
                                showBookmarkEditor.toggle()
                            }
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: "bookmark")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(XiaoyaPalette.statusAmber)
                                Text("读到半页停下来了？记个小书签（可选）")
                                    .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .semibold))
                                    .foregroundStyle(XiaoyaPalette.ink)
                                Spacer()
                                Image(systemName: showBookmarkEditor || !ctx.bookmarkPageText.isEmpty ? "chevron.up" : "chevron.down")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(XiaoyaPalette.tertiaryInk)
                            }
                        }
                        .buttonStyle(.plain)
                        .xiaoyaPointerHover()

                        if showBookmarkEditor || !ctx.bookmarkPageText.isEmpty {
                            HStack(spacing: 10) {
                                TextField("停读页码，如 15", text: Binding(
                                    get: { controller.stage?.bookmarkPageText ?? "" },
                                    set: { controller.stage?.bookmarkPageText = $0 }
                                ))
                                .textFieldStyle(.roundedBorder)
                                .font(XiaoyaType.system(XiaoyaType.body))
                                .frame(width: 160)

                                TextField("记到哪一段，如 第 2 段", text: Binding(
                                    get: { controller.stage?.bookmarkNote ?? "" },
                                    set: { controller.stage?.bookmarkNote = $0 }
                                ))
                                .textFieldStyle(.roundedBorder)
                                .font(XiaoyaType.system(XiaoyaType.body))
                            }
                        }
                    }
                    .padding(14)
                    .background(XiaoyaPalette.cardSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(XiaoyaPalette.hairline, lineWidth: 1))
                }
                .padding(20)
            }

            XiaoyaHairlineDivider()
            HStack {
                Text("确认后就记录今天的阅读页数，并出小问题考考你")
                    .font(XiaoyaType.system(XiaoyaType.subhead))
                    .foregroundStyle(XiaoyaPalette.secondaryInk)
                Spacer()
                Button {
                    Task { await controller.confirmActualPagesAndEnterReview() }
                } label: {
                    Label(controller.isSubmittingStage ? "正在生成回顾…" : "确认实读，进入回顾", systemImage: "arrow.right.circle.fill")
                        .font(XiaoyaType.rounded(XiaoyaType.body, weight: .bold))
                }
                .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent))
                .disabled(ctx.selectedPages.isEmpty || controller.isSubmittingStage)
                .xiaoyaPointerHover(enabled: !ctx.selectedPages.isEmpty && !controller.isSubmittingStage)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
            .background(XiaoyaPalette.cardSurface)
        }
    }

    private func statPill(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(XiaoyaType.system(XiaoyaType.caption))
                .foregroundStyle(XiaoyaPalette.secondaryInk)
            Text(value)
                .font(XiaoyaType.rounded(XiaoyaType.cardTitle, weight: .bold))
                .foregroundStyle(XiaoyaPalette.ink)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(XiaoyaPalette.cardSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(XiaoyaPalette.hairline, lineWidth: 1))
    }

    // MARK: Phase 3 — Step 2 Frozen Snapshot Review, PDF 409 Fallback, Manual Submit

    private func reviewPhase(_ ctx: PaperReadingStageContext) -> some View {
        VStack(spacing: 0) {
            if let log = ctx.activeLog {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        HStack(spacing: 12) {
                            Image(systemName: "doc.text.fill")
                                .font(.system(size: 16))
                                .foregroundStyle(accent)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("已保存实读记录：\(log.pageRangeText)" + (log.repeatPageCount > 0 ? "（含重读 \(log.repeatPageCount) 页）" : ""))
                                    .font(XiaoyaType.rounded(XiaoyaType.body, weight: .bold))
                                    .foregroundStyle(XiaoyaPalette.ink)
                                if !log.snapshot.annotationHint.isEmpty {
                                    Text("旁批提醒：\(XiaoyaTextSanitizer.clean(log.snapshot.annotationHint))")
                                        .font(XiaoyaType.system(XiaoyaType.subhead))
                                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                                }
                            }
                            Spacer()
                        }
                        .padding(14)
                        .background(XiaoyaPalette.cardSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(XiaoyaPalette.hairline, lineWidth: 1))

                        if let result = ctx.lastReviewResult {
                            rewardSettlementCard(result, isFree: ctx.isFreeReading)
                        }

                        if log.snapshot.questions.isEmpty {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("本次实读范围没有额外巩固题")
                                    .font(XiaoyaType.rounded(XiaoyaType.sectionTitle, weight: .bold))
                                    .foregroundStyle(XiaoyaPalette.ink)
                                Text("请确认已读完本次纸书页，再点击右下角「确认完成」。")
                                    .font(XiaoyaType.system(XiaoyaType.body))
                                    .foregroundStyle(XiaoyaPalette.secondaryInk)
                            }
                            .padding(16)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(XiaoyaPalette.cardSurface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(XiaoyaPalette.hairline, lineWidth: 1))
                        } else {
                            ForEach(Array(log.snapshot.questions.enumerated()), id: \.element.id) { idx, q in
                                questionCard(index: idx + 1, question: q, log: log, ctx: ctx)
                            }
                        }

                        if !log.snapshot.words.isEmpty {
                            VStack(alignment: .leading, spacing: 10) {
                                Text("本段好词积累")
                                    .font(XiaoyaType.rounded(XiaoyaType.sectionTitle, weight: .bold))
                                    .foregroundStyle(XiaoyaPalette.ink)
                                ForEach(log.snapshot.words) { word in
                                    let added = word.inWordBank || controller.addedWordTexts.contains(word.text)
                                    HStack(spacing: 12) {
                                        VStack(alignment: .leading, spacing: 4) {
                                            HStack(spacing: 8) {
                                                Text(XiaoyaTextSanitizer.clean(word.text))
                                                    .font(XiaoyaType.kaiti(XiaoyaType.hanzi, weight: .bold))
                                                    .foregroundStyle(XiaoyaPalette.ink)
                                                if !word.pinyin.isEmpty {
                                                    Text(word.pinyin)
                                                        .font(XiaoyaType.system(XiaoyaType.subhead))
                                                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                                                }
                                            }
                                            if !word.meaning.isEmpty {
                                                Text(XiaoyaTextSanitizer.clean(word.meaning))
                                                    .font(XiaoyaType.system(XiaoyaType.subhead))
                                                    .foregroundStyle(XiaoyaPalette.secondaryInk)
                                            }
                                        }
                                        Spacer()
                                        Button(added ? "已在默写词本" : "加入默写词本") {
                                            Task {
                                                await controller.addWordToDictation(
                                                    word,
                                                    bookTitle: ctx.book.title,
                                                    lessonTitle: ctx.lesson?.title ?? "纸书伴读"
                                                )
                                            }
                                        }
                                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                                        .disabled(added)
                                        .xiaoyaPointerHover(enabled: !added)
                                    }
                                    .padding(14)
                                    .background(XiaoyaPalette.cardSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(XiaoyaPalette.hairline, lineWidth: 1))
                                }
                            }
                        }

                        if ctx.schedule != nil && !log.isReviewed {
                            Toggle(isOn: Binding(
                                get: { controller.stage?.completeScheduleChecked ?? true },
                                set: { controller.stage?.completeScheduleChecked = $0 }
                            )) {
                                Text("今天这讲已经读完，标记今日任务完成（待会儿还要继续读可先取消勾选）")
                                    .font(XiaoyaType.system(XiaoyaType.body, weight: .medium))
                                    .foregroundStyle(XiaoyaPalette.ink)
                            }
                            .toggleStyle(.checkbox)
                            .padding(.top, 4)
                        }
                    }
                    .padding(20)
                }

                XiaoyaHairlineDivider()
                HStack(spacing: 12) {
                    if !log.isReviewed {
                        Button("稍后补答") {
                            controller.exitStage()
                        }
                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                        .xiaoyaPointerHover()
                    }
                    Spacer()
                    if log.isReviewed {
                        Button("完成并返回") {
                            controller.exitStage()
                        }
                        .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent))
                        .xiaoyaPointerHover()
                    } else {
                        let ready = log.snapshot.questions.allSatisfy { ctx.selectedAnswers[$0.id] != nil }
                        Button {
                            Task { await controller.submitCurrentReview() }
                        } label: {
                            Label(
                                controller.isSubmittingStage ? "正在提交…" : (log.snapshot.questions.isEmpty ? "确认完成" : "确认交卷并完成"),
                                systemImage: "checkmark.seal.fill"
                            )
                            .font(XiaoyaType.rounded(XiaoyaType.body, weight: .bold))
                        }
                        .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent))
                        .disabled(!ready || controller.isSubmittingStage)
                        .xiaoyaPointerHover(enabled: ready && !controller.isSubmittingStage)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 14)
                .background(XiaoyaPalette.cardSurface)
            }
        }
    }

    private func questionCard(index: Int, question: PlatformPaperQuestion, log: PlatformPaperLog, ctx: PaperReadingStageContext) -> some View {
        let answerRec = log.answers.first(where: { $0.questionId == question.id })
        let chosen = answerRec?.selectedIndex ?? ctx.selectedAnswers[question.id]
        let isReviewed = log.isReviewed

        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text("第 \(index) 题")
                    .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .bold))
                    .foregroundStyle(accent)
                Text(question.pageStart == question.pageEnd ? "纸书第 \(question.pageStart) 页" : "纸书第 \(question.pageStart)–\(question.pageEnd) 页")
                    .font(XiaoyaType.system(XiaoyaType.caption))
                    .foregroundStyle(XiaoyaPalette.secondaryInk)
                if question.isPrediction {
                    Text("防剧透预测题")
                        .font(XiaoyaType.system(XiaoyaType.caption, weight: .semibold))
                        .foregroundStyle(XiaoyaPalette.statusAmber)
                }
                Spacer()
                if isReviewed, let pages = question.sourcePages, !pages.isEmpty {
                    Button {
                        controller.openQuestionPDFReader(
                            logId: log.id,
                            question: question,
                            pdfRevision: log.pdfRevision
                        )
                    } label: {
                        Label("全屏回看原页", systemImage: "doc.richtext")
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                    .xiaoyaPointerHover()
                }
            }

            Text(XiaoyaTextSanitizer.clean(question.prompt))
                .font(XiaoyaType.rounded(XiaoyaType.sectionTitle, weight: .semibold))
                .foregroundStyle(XiaoyaPalette.ink)

            VStack(spacing: 8) {
                ForEach(Array(question.options.enumerated()), id: \.offset) { optIdx, optText in
                    let isSelected = chosen == optIdx
                    let isCorrectOption = isReviewed && question.correctIndex == optIdx
                    let isWrongSelected = isReviewed && isSelected && question.correctIndex != optIdx

                    Button {
                        guard !isReviewed else { return }
                        controller.stage?.selectedAnswers[question.id] = optIdx
                    } label: {
                        HStack(spacing: 10) {
                            Text(String(UnicodeScalar(65 + optIdx)!))
                                .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .bold))
                                .frame(width: 26, height: 26)
                                .foregroundStyle((isSelected || isCorrectOption) ? Color.white : XiaoyaPalette.ink)
                                .background(
                                    isWrongSelected ? XiaoyaPalette.statusCoral : ((isSelected || isCorrectOption) ? accent : XiaoyaPalette.subtleSurface),
                                    in: Circle()
                                )
                            Text(XiaoyaTextSanitizer.clean(optText))
                                .font(XiaoyaType.system(XiaoyaType.body, weight: (isSelected || isCorrectOption) ? .semibold : .regular))
                                .foregroundStyle(XiaoyaPalette.ink)
                                .multilineTextAlignment(.leading)
                            Spacer()
                        }
                        .padding(12)
                        .background(
                            isWrongSelected ? XiaoyaPalette.statusCoral.opacity(0.09)
                                : (isCorrectOption || isSelected ? accent.opacity(0.11) : XiaoyaPalette.cardSurface),
                            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .stroke(isWrongSelected ? XiaoyaPalette.statusCoral : ((isSelected || isCorrectOption) ? accent : XiaoyaPalette.strongHairline), lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                    .disabled(isReviewed)
                    .xiaoyaPointerHover(enabled: !isReviewed)
                }
            }

            if isReviewed, let explanation = question.explanation, !explanation.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    if let excerpt = question.excerpt, !excerpt.isEmpty {
                        Text("原文位置：\(XiaoyaTextSanitizer.clean(excerpt))")
                            .font(XiaoyaType.system(XiaoyaType.caption))
                            .foregroundStyle(XiaoyaPalette.secondaryInk)
                    }
                    Text("解析：\(XiaoyaTextSanitizer.clean(explanation))")
                        .font(XiaoyaType.system(XiaoyaType.subhead))
                        .foregroundStyle(XiaoyaPalette.ink)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(XiaoyaPalette.subtleSurface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        }
        .padding(16)
        .background(XiaoyaPalette.cardSurface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(XiaoyaPalette.hairline, lineWidth: 1))
    }

    private func rewardSettlementCard(_ res: PlatformPaperReviewSubmitResponse, isFree: Bool) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "checkmark.seal.fill")
                .font(.system(size: 18))
                .foregroundStyle(accent)
            VStack(alignment: .leading, spacing: 3) {
                Text("回顾已完成（答对 \(res.log.correctCount) / \(res.log.totalQuestions) 题）")
                    .font(XiaoyaType.rounded(XiaoyaType.body, weight: .bold))
                    .foregroundStyle(XiaoyaPalette.ink)
                if isFree {
                    Text("自由翻读的页数已经记录好啦，并已记入书鲸卡（001）！")
                        .font(XiaoyaType.system(XiaoyaType.subhead, weight: .medium))
                        .foregroundStyle(accent)
                } else if res.growthReward.energy > 0 {
                    Text("今日伴读奖励已到账：果园 +\(res.growthReward.energy) 能量、+\(res.growthReward.stars) 星星，并已记入书鲸卡（001）！")
                        .font(XiaoyaType.system(XiaoyaType.subhead, weight: .medium))
                        .foregroundStyle(accent)
                } else if res.growthReward.duplicate {
                    Text("今日任务已完成（今天的阅读奖励已经领过啦）。")
                        .font(XiaoyaType.system(XiaoyaType.subhead))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                } else {
                    Text("本次阅读回顾已保存，读完其余页数后再标记今日任务完成即可。")
                        .font(XiaoyaType.system(XiaoyaType.subhead))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                }
            }
            Spacer()
        }
        .padding(14)
        .background(accent.opacity(0.09), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(accent.opacity(0.30), lineWidth: 1))
    }

    private func formatDuration(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.rounded()))
        return String(format: "%02d:%02d", total / 60, total % 60)
    }
}
