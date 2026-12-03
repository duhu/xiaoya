import AppKit
import QuartzCore

@MainActor
final class DesktopFocusOverlayView: NSView {
    private let shade = CAShapeLayer()
    private var apertureFromTop: CGRect?
    private var cornerRadius: CGFloat = 0
    private var isShading = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        shade.fillColor = NSColor.black.cgColor
        shade.fillRule = .evenOdd
        shade.opacity = 0
        layer?.addSublayer(shade)
        setAccessibilityElement(false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        updatePath()
    }

    func show(aperture: CGRect?, cornerRadius: CGFloat, animated: Bool = true) {
        if let aperture {
            apertureFromTop = aperture
            self.cornerRadius = cornerRadius
            updatePath()
        }

        let shouldShade = aperture != nil
        guard shouldShade != isShading else { return }
        isShading = shouldShade
        let previousOpacity = shade.presentation()?.opacity ?? shade.opacity
        let opacity: Float = shouldShade ? 1 : 0
        shade.removeAnimation(forKey: "desktopFocusOpacity")
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        shade.opacity = opacity
        CATransaction.commit()

        if animated && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            let animation = CABasicAnimation(keyPath: "opacity")
            animation.fromValue = previousOpacity
            animation.toValue = opacity
            animation.duration = 0.16
            animation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            shade.add(animation, forKey: "desktopFocusOpacity")
        }
    }

    private func updatePath() {
        let path = CGMutablePath()
        path.addRect(bounds)
        if let apertureFromTop {
            let aperture = CGRect(
                x: apertureFromTop.minX,
                y: bounds.height - apertureFromTop.maxY,
                width: apertureFromTop.width,
                height: apertureFromTop.height
            ).intersection(bounds)
            if !aperture.isEmpty {
                let radius = min(cornerRadius, aperture.width / 2, aperture.height / 2)
                path.addRoundedRect(in: aperture, cornerWidth: radius, cornerHeight: radius)
            }
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        shade.frame = bounds
        shade.path = path
        CATransaction.commit()
    }
}
