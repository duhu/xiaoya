import AppKit
import WebKit

@MainActor
final class EmbeddedWidgetHostView: NSView {
    let webView: WKWebView
    let expandButton: NSButton
    private let glassBackdropView: NSView
    private let expandBackdropView: NSView
    private var trackingAreaRef: NSTrackingArea?
    private var hoverRevealEnabled = true
    private var isPointerInside = false

    init(webView: WKWebView, expandButton: NSButton) {
        self.webView = webView
        self.expandButton = expandButton
        self.glassBackdropView = NativeGlassFactory.makeSurfaceView(cornerRadius: 24)
        self.expandBackdropView = NativeGlassFactory.makeSurfaceView(cornerRadius: 15)
        super.init(frame: .zero)
        wantsLayer = true
        layer?.masksToBounds = true
        translatesAutoresizingMaskIntoConstraints = true

        glassBackdropView.translatesAutoresizingMaskIntoConstraints = true
        glassBackdropView.autoresizingMask = [.width, .height]
        glassBackdropView.frame = bounds
        addSubview(glassBackdropView)

        webView.translatesAutoresizingMaskIntoConstraints = true
        webView.autoresizingMask = [.width, .height]
        webView.frame = bounds
        addSubview(webView)

        expandBackdropView.translatesAutoresizingMaskIntoConstraints = true
        expandBackdropView.autoresizingMask = [.minXMargin, .minYMargin]
        expandBackdropView.alphaValue = 0
        expandBackdropView.isHidden = true
        addSubview(expandBackdropView)

        expandButton.translatesAutoresizingMaskIntoConstraints = true
        expandButton.autoresizingMask = [.minXMargin, .minYMargin]
        expandButton.alphaValue = 0
        expandButton.isHidden = true
        addSubview(expandButton)
        positionExpandButton()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func setGlassBackdropEnabled(_ enabled: Bool, cornerRadius: CGFloat) {
        glassBackdropView.isHidden = !enabled
        if #available(macOS 26.0, *), let glass = glassBackdropView as? NSGlassEffectView {
            glass.cornerRadius = cornerRadius
        } else {
            glassBackdropView.layer?.cornerRadius = cornerRadius
        }
        webView.setValue(!enabled, forKey: "drawsBackground")
        layer?.borderWidth = enabled ? 0.85 : 0
    }

    func applyGlassTone(_ glassTone: String) {
        let isDark = glassTone == "dark"
        let tint: NSColor = {
            switch glassTone {
            case "clear": return NSColor.white.withAlphaComponent(0.08)
            case "dark": return NSColor.black.withAlphaComponent(0.28)
            default: return NSColor.white.withAlphaComponent(0.22)
            }
        }()
        if #available(macOS 26.0, *), let glass = glassBackdropView as? NSGlassEffectView {
            glass.tintColor = tint
        } else {
            glassBackdropView.wantsLayer = true
            glassBackdropView.layer?.backgroundColor = tint.cgColor
        }
        layer?.borderColor = NSColor.white.withAlphaComponent(isDark ? 0.24 : 0.62).cgColor
    }

    override func layout() {
        super.layout()
        glassBackdropView.frame = bounds
        webView.frame = bounds
        positionExpandButton()
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingAreaRef {
            removeTrackingArea(existing)
        }
        let area = NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingAreaRef = area
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        isPointerInside = true
        updateExpandButtonVisibility(animated: true)
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        isPointerInside = false
        updateExpandButtonVisibility(animated: true)
    }

    func setHoverRevealEnabled(_ enabled: Bool) {
        hoverRevealEnabled = enabled
        if !enabled || isHidden {
            isPointerInside = false
        } else if let window {
            let loc = convert(window.mouseLocationOutsideOfEventStream, from: nil)
            isPointerInside = bounds.contains(loc)
        }
        updateExpandButtonVisibility(animated: false)
    }

    private func positionExpandButton() {
        let btnSize: CGFloat = 30
        let inset: CGFloat = 10
        let rect = NSRect(
            x: bounds.width - btnSize - inset,
            y: bounds.height - btnSize - inset,
            width: btnSize,
            height: btnSize
        )
        expandBackdropView.frame = rect
        expandButton.frame = rect
    }

    private func updateExpandButtonVisibility(animated: Bool) {
        let shouldShow = hoverRevealEnabled && isPointerInside && !isHidden
        if shouldShow {
            expandBackdropView.isHidden = false
            expandButton.isHidden = false
            if animated {
                NSAnimationContext.runAnimationGroup { ctx in
                    ctx.duration = 0.16
                    expandBackdropView.animator().alphaValue = 1
                    expandButton.animator().alphaValue = 1
                }
            } else {
                expandBackdropView.alphaValue = 1
                expandButton.alphaValue = 1
            }
        } else {
            if animated {
                NSAnimationContext.runAnimationGroup({ ctx in
                    ctx.duration = 0.18
                    expandBackdropView.animator().alphaValue = 0
                    expandButton.animator().alphaValue = 0
                }, completionHandler: { [weak self] in
                    Task { @MainActor [weak self] in
                        guard let self else { return }
                        if !(self.hoverRevealEnabled && self.isPointerInside && !self.isHidden) {
                            self.expandBackdropView.isHidden = true
                            self.expandButton.isHidden = true
                        }
                    }
                })
            } else {
                expandBackdropView.alphaValue = 0
                expandBackdropView.isHidden = true
                expandButton.alphaValue = 0
                expandButton.isHidden = true
            }
        }
    }
}
