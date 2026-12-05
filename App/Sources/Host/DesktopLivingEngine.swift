import AppKit
import SwiftUI
import XiaoyaCore

// MARK: - Living Engine v1: Shared Environment, Spatial Entity Registry & Interaction Shell

enum LivingEntityKind: String, Codable, Equatable, Sendable {
    case pet
    case tree
    case wildlife
    case plant
}

struct DesktopLivingAnchor: Identifiable, Equatable, Sendable {
    let id: String
    let kind: LivingEntityKind
    let footPointInRoot: CGPoint
    let boundsInRoot: CGRect
    let hasRipeFruit: Bool
    let stage: Int
    let speciesName: String

    func isApproximatelyEqual(to other: DesktopLivingAnchor) -> Bool {
        id == other.id
            && kind == other.kind
            && hasRipeFruit == other.hasRipeFruit
            && stage == other.stage
            && speciesName == other.speciesName
            && abs(footPointInRoot.x - other.footPointInRoot.x) < 1.5
            && abs(footPointInRoot.y - other.footPointInRoot.y) < 1.5
            && abs(boundsInRoot.width - other.boundsInRoot.width) < 1.5
            && abs(boundsInRoot.height - other.boundsInRoot.height) < 1.5
    }
}

enum TreePulseKind: Equatable, Sendable {
    case starFed
    case fruitPicked
    case dabingVisit
    case stageUp
    case tapped
}

/// Shared environmental simulation & spatial registry for all living desktop entities
/// (Dabing, potted botanical trees, and future desktop wildlife/plants).
@MainActor
final class DesktopEnvironment: ObservableObject {
    @Published var focusActive: Bool = false
    @Published var focusMood: FocusClockState = .focus
    @Published private(set) var focusCardFrameInRoot: CGRect? = nil
    @Published private(set) var anchors: [String: DesktopLivingAnchor] = [:]
    @Published private(set) var treePulseNonce: Int = 0
    @Published private(set) var lastTreePulseKind: TreePulseKind = .dabingVisit
    @Published private(set) var lastTreePulseTime: Date = .distantPast

    var primaryDesktopTree: DesktopLivingAnchor? {
        anchors["desktop.primary-tree"] ?? anchors.values.first(where: { $0.kind == .tree })
    }

    func publishFocusCardFrame(_ rect: CGRect) {
        guard rect.width > 40, rect.height > 40 else { return }
        if let existing = focusCardFrameInRoot,
           abs(existing.minX - rect.minX) < 1.5,
           abs(existing.minY - rect.minY) < 1.5,
           abs(existing.width - rect.width) < 1.5,
           abs(existing.height - rect.height) < 1.5 {
            return
        }
        focusCardFrameInRoot = rect
    }

    func clearFocusCardFrame() {
        focusCardFrameInRoot = nil
    }

    /// Unified meadow breeze shared across desktop trees, Dabing's scarf, and courtyard foliage.
    /// Gently calms down during distracted focus states (matching Xiaomi Growth mood rules).
    func wind(at timeSec: Double, normX: Double) -> Double {
        let mild = (focusActive && focusMood == .distracted) ? 0.12 : 1.0
        return ForestYardGeometry.meadowWind(timeSec: timeSec, normX: normX) * mild
    }

    func registerAnchor(_ anchor: DesktopLivingAnchor) {
        if let existing = anchors[anchor.id], existing.isApproximatelyEqual(to: anchor) {
            return
        }
        anchors[anchor.id] = anchor
    }

    func unregisterAnchor(id: String) {
        guard anchors[id] != nil else { return }
        anchors.removeValue(forKey: id)
    }

    func triggerTreePulse(_ kind: TreePulseKind) {
        lastTreePulseKind = kind
        lastTreePulseTime = Date()
        treePulseNonce &+= 1
    }
}

// MARK: - Unified Right-Click Monitor & Interaction Shell for Desktop Living Entities

@MainActor
final class DesktopEntityRightClickMonitor: ObservableObject {
    private nonisolated(unsafe) var monitor: Any?
    var isTargetHovered: Bool = false
    var onRightClick: (() -> Void)?

    func start() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .rightMouseDown) { [weak self] event in
            guard let self, self.isTargetHovered else { return event }
            DispatchQueue.main.async {
                self.onRightClick?()
            }
            return nil
        }
    }

    func stop() {
        if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
    }

    deinit {
        if let monitor {
            NSEvent.removeMonitor(monitor)
        }
    }
}

private struct DesktopEntityRightClickModifier: ViewModifier {
    let enabled: Bool
    let onHoverChanged: ((Bool) -> Void)?
    let onRightClick: () -> Void

    @StateObject private var monitor = DesktopEntityRightClickMonitor()

    func body(content: Content) -> some View {
        content
            .onHover { hovering in
                monitor.isTargetHovered = hovering
                onHoverChanged?(hovering)
            }
            .onAppear {
                monitor.onRightClick = {
                    guard enabled else { return }
                    onRightClick()
                }
                monitor.start()
            }
            .onChange(of: enabled) { _, newEnabled in
                monitor.onRightClick = {
                    guard newEnabled else { return }
                    onRightClick()
                }
            }
            .onDisappear {
                monitor.stop()
            }
    }
}

extension View {
    func desktopEntityRightClick(
        enabled: Bool,
        onHoverChanged: ((Bool) -> Void)? = nil,
        onRightClick: @escaping () -> Void
    ) -> some View {
        modifier(DesktopEntityRightClickModifier(
            enabled: enabled,
            onHoverChanged: onHoverChanged,
            onRightClick: onRightClick
        ))
    }
}

// MARK: - Shared Living Entity Visual Effects (Ambient Halo + Joy Bounce + Sparkle Burst)

enum DesktopLivingFX {
    /// Returns a damped elastic squash-and-stretch factor `(sx, sy)` around the entity's foot anchor.
    static func pulseSquash(since pulseTime: Date, now: Date) -> (sx: CGFloat, sy: CGFloat) {
        let age = now.timeIntervalSince(pulseTime)
        guard age >= 0, age < 0.72 else { return (1.0, 1.0) }
        let damp = exp(-5.2 * age) * sin(age * 16.0)
        return (CGFloat(1.0 - 0.06 * damp), CGFloat(1.0 + 0.08 * damp))
    }

    /// Draws an expanding sparkle/heart burst around a living entity when interacted with or visited.
    static func drawPulseBurst(
        in ctx: GraphicsContext,
        center: CGPoint,
        radius: CGFloat,
        kind: TreePulseKind,
        since pulseTime: Date,
        now: Date
    ) {
        let age = now.timeIntervalSince(pulseTime)
        guard age >= 0, age < 1.15 else { return }
        let progress = min(1.0, age / 1.15)
        let alpha = max(0, 1.0 - progress)
        let count = kind == .stageUp ? 10 : (kind == .tapped ? 5 : 7)
        let glyph: String = (kind == .dabingVisit) ? "♥" : (kind == .tapped ? "🍃" : "✦")
        let color: Color = {
            switch kind {
            case .dabingVisit: return Color(red: 0.91, green: 0.45, blue: 0.56)
            case .fruitPicked: return Color(red: 0.95, green: 0.62, blue: 0.22)
            case .starFed, .stageUp: return Color(red: 0.96, green: 0.75, blue: 0.22)
            case .tapped: return Color(red: 0.20, green: 0.68, blue: 0.42)
            }
        }()

        var burstCtx = ctx
        burstCtx.opacity = alpha
        for i in 0..<count {
            let angle = (Double(i) / Double(count)) * 2.0 * .pi - .pi * 0.5
            let dist = radius * CGFloat(0.32 + 0.68 * progress)
            let lift = CGFloat(progress * 26.0)
            let px = center.x + CGFloat(cos(angle)) * dist
            let py = center.y + CGFloat(sin(angle)) * dist * 0.75 - lift
            let sz: CGFloat = (kind == .stageUp ? 14 : 11) * CGFloat(0.75 + 0.35 * (1.0 - progress))
            burstCtx.draw(
                Text(glyph).font(.system(size: sz, weight: .bold)).foregroundStyle(color),
                at: CGPoint(x: px, y: py)
            )
        }
    }
}
