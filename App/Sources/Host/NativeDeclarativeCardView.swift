import Charts
import SwiftUI
import XiaoyaCore

// MARK: - Declarative Native Card Schema (JSON -> Native SwiftUI + Liquid Glass + Swift Charts)

struct DeclarativeCardDocument: Codable, Sendable, Equatable {
    let schemaVersion: Int
    let accentHex: String?
    let root: DeclarativeCardNode

    static func decode(from data: Data) -> DeclarativeCardDocument? {
        try? JSONDecoder().decode(DeclarativeCardDocument.self, from: data)
    }

    static func decode(from fileURL: URL) -> DeclarativeCardDocument? {
        guard let data = try? Data(contentsOf: fileURL) else { return nil }
        return decode(from: data)
    }
}

struct DeclarativeChartPoint: Codable, Sendable, Equatable, Identifiable {
    let label: String
    let value: Double

    var id: String { label }
}

indirect enum DeclarativeCardNode: Codable, Sendable, Equatable {
    case vstack(spacing: Double?, alignment: String?, children: [DeclarativeCardNode])
    case hstack(spacing: Double?, alignment: String?, children: [DeclarativeCardNode])
    case spacer
    case divider
    case text(content: String, style: String?, tone: String?)
    case badge(label: String, symbol: String?, tone: String?)
    case icon(symbol: String, size: Double?, tone: String?)
    case progress(value: Double, total: Double, style: String?, label: String?)
    case chart(kind: String?, points: [DeclarativeChartPoint], unit: String?)
    case button(label: String, symbol: String?, actionId: String, style: String?)
    case toggle(label: String, isOn: Bool, actionId: String)

    private enum CodingKeys: String, CodingKey {
        case type, spacing, alignment, children
        case content, style, tone
        case label, symbol, size
        case value, total
        case kind, points, unit
        case actionId, isOn
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let type = try c.decode(String.self, forKey: .type)
        switch type {
        case "vstack":
            self = .vstack(
                spacing: try c.decodeIfPresent(Double.self, forKey: .spacing),
                alignment: try c.decodeIfPresent(String.self, forKey: .alignment),
                children: try c.decodeIfPresent([DeclarativeCardNode].self, forKey: .children) ?? []
            )
        case "hstack":
            self = .hstack(
                spacing: try c.decodeIfPresent(Double.self, forKey: .spacing),
                alignment: try c.decodeIfPresent(String.self, forKey: .alignment),
                children: try c.decodeIfPresent([DeclarativeCardNode].self, forKey: .children) ?? []
            )
        case "spacer":
            self = .spacer
        case "divider":
            self = .divider
        case "text":
            self = .text(
                content: try c.decode(String.self, forKey: .content),
                style: try c.decodeIfPresent(String.self, forKey: .style),
                tone: try c.decodeIfPresent(String.self, forKey: .tone)
            )
        case "badge":
            self = .badge(
                label: try c.decode(String.self, forKey: .label),
                symbol: try c.decodeIfPresent(String.self, forKey: .symbol),
                tone: try c.decodeIfPresent(String.self, forKey: .tone)
            )
        case "icon":
            self = .icon(
                symbol: try c.decode(String.self, forKey: .symbol),
                size: try c.decodeIfPresent(Double.self, forKey: .size),
                tone: try c.decodeIfPresent(String.self, forKey: .tone)
            )
        case "progress":
            self = .progress(
                value: try c.decode(Double.self, forKey: .value),
                total: try c.decode(Double.self, forKey: .total),
                style: try c.decodeIfPresent(String.self, forKey: .style),
                label: try c.decodeIfPresent(String.self, forKey: .label)
            )
        case "chart":
            self = .chart(
                kind: try c.decodeIfPresent(String.self, forKey: .kind),
                points: try c.decodeIfPresent([DeclarativeChartPoint].self, forKey: .points) ?? [],
                unit: try c.decodeIfPresent(String.self, forKey: .unit)
            )
        case "button":
            self = .button(
                label: try c.decode(String.self, forKey: .label),
                symbol: try c.decodeIfPresent(String.self, forKey: .symbol),
                actionId: try c.decode(String.self, forKey: .actionId),
                style: try c.decodeIfPresent(String.self, forKey: .style)
            )
        case "toggle":
            self = .toggle(
                label: try c.decode(String.self, forKey: .label),
                isOn: try c.decodeIfPresent(Bool.self, forKey: .isOn) ?? false,
                actionId: try c.decode(String.self, forKey: .actionId)
            )
        default:
            self = .text(content: "[\(type)]", style: "caption", tone: "secondary")
        }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case let .vstack(spacing, alignment, children):
            try c.encode("vstack", forKey: .type)
            try c.encodeIfPresent(spacing, forKey: .spacing)
            try c.encodeIfPresent(alignment, forKey: .alignment)
            try c.encode(children, forKey: .children)
        case let .hstack(spacing, alignment, children):
            try c.encode("hstack", forKey: .type)
            try c.encodeIfPresent(spacing, forKey: .spacing)
            try c.encodeIfPresent(alignment, forKey: .alignment)
            try c.encode(children, forKey: .children)
        case .spacer:
            try c.encode("spacer", forKey: .type)
        case .divider:
            try c.encode("divider", forKey: .type)
        case let .text(content, style, tone):
            try c.encode("text", forKey: .type)
            try c.encode(content, forKey: .content)
            try c.encodeIfPresent(style, forKey: .style)
            try c.encodeIfPresent(tone, forKey: .tone)
        case let .badge(label, symbol, tone):
            try c.encode("badge", forKey: .type)
            try c.encode(label, forKey: .label)
            try c.encodeIfPresent(symbol, forKey: .symbol)
            try c.encodeIfPresent(tone, forKey: .tone)
        case let .icon(symbol, size, tone):
            try c.encode("icon", forKey: .type)
            try c.encode(symbol, forKey: .symbol)
            try c.encodeIfPresent(size, forKey: .size)
            try c.encodeIfPresent(tone, forKey: .tone)
        case let .progress(value, total, style, label):
            try c.encode("progress", forKey: .type)
            try c.encode(value, forKey: .value)
            try c.encode(total, forKey: .total)
            try c.encodeIfPresent(style, forKey: .style)
            try c.encodeIfPresent(label, forKey: .label)
        case let .chart(kind, points, unit):
            try c.encode("chart", forKey: .type)
            try c.encodeIfPresent(kind, forKey: .kind)
            try c.encode(points, forKey: .points)
            try c.encodeIfPresent(unit, forKey: .unit)
        case let .button(label, symbol, actionId, style):
            try c.encode("button", forKey: .type)
            try c.encode(label, forKey: .label)
            try c.encodeIfPresent(symbol, forKey: .symbol)
            try c.encode(actionId, forKey: .actionId)
            try c.encodeIfPresent(style, forKey: .style)
        case let .toggle(label, isOn, actionId):
            try c.encode("toggle", forKey: .type)
            try c.encode(label, forKey: .label)
            try c.encode(isOn, forKey: .isOn)
            try c.encode(actionId, forKey: .actionId)
        }
    }
}

// MARK: - Adapters from AppSummary JSON & Built-in Showcase

extension DeclarativeCardDocument {
    static func fromSummary(appName: String, summary: JSONValue) -> DeclarativeCardDocument? {
        guard let obj = summary.objectValue,
              let title = obj["title"]?.stringValue else { return nil }
        let subtitle = obj["subtitle"]?.stringValue
        let badge = obj["badge"]?.stringValue
        let tone = obj["tone"]?.stringValue ?? "accent"

        var children: [DeclarativeCardNode] = [
            .hstack(spacing: 8, alignment: "center", children: [
                .icon(symbol: "sparkles", size: 14, tone: tone),
                .text(content: appName, style: "headline", tone: "primary"),
                .spacer,
                badge.map { .badge(label: $0, symbol: nil, tone: tone) } ?? .spacer,
            ]),
            .text(content: title, style: "title", tone: "primary"),
        ]

        if let subtitle, !subtitle.isEmpty {
            children.append(.text(content: subtitle, style: "caption", tone: "secondary"))
        }

        if let pObj = obj["progress"]?.objectValue,
           let cur = pObj["current"]?.intValue,
           let tot = pObj["total"]?.intValue, tot > 0 {
            children.append(
                .progress(value: Double(cur), total: Double(tot), style: "bar", label: "\(cur)/\(tot)")
            )
        }

        children.append(.spacer)
        children.append(
            .hstack(spacing: 8, alignment: "center", children: [
                .button(label: "打开应用", symbol: "arrow.up.right", actionId: "open-app", style: "primary"),
            ])
        )

        return DeclarativeCardDocument(
            schemaVersion: 1,
            accentHex: nil,
            root: .vstack(spacing: 10, alignment: "leading", children: children)
        )
    }

    static func sampleLearningShowcase(appName: String) -> DeclarativeCardDocument {
        DeclarativeCardDocument(
            schemaVersion: 1,
            accentHex: nil,
            root: .vstack(spacing: 10, alignment: "leading", children: [
                .hstack(spacing: 8, alignment: "center", children: [
                    .icon(symbol: "chart.bar.fill", size: 14, tone: "accent"),
                    .text(content: appName, style: "headline", tone: "primary"),
                    .spacer,
                    .badge(label: "原生卡片", symbol: "sparkles", tone: "accent"),
                ]),
                .hstack(spacing: 12, alignment: "center", children: [
                    .vstack(spacing: 2, alignment: "leading", children: [
                        .text(content: "本周专注 145 分钟", style: "title", tone: "primary"),
                        .text(content: "由 JSON Schema 驱动 · 原生 SwiftUI + Swift Charts 渲染", style: "caption", tone: "secondary"),
                    ]),
                    .spacer,
                    .progress(value: 3, total: 4, style: "ring", label: "3/4"),
                ]),
                .chart(
                    kind: "bar",
                    points: [
                        DeclarativeChartPoint(label: "一", value: 25),
                        DeclarativeChartPoint(label: "二", value: 30),
                        DeclarativeChartPoint(label: "三", value: 15),
                        DeclarativeChartPoint(label: "四", value: 40),
                        DeclarativeChartPoint(label: "五", value: 35),
                    ],
                    unit: "分"
                ),
                .hstack(spacing: 8, alignment: "center", children: [
                    .button(label: "继续学习", symbol: "play.fill", actionId: "open-app", style: "primary"),
                    .button(label: "打卡 +1", symbol: "checkmark", actionId: "quick-checkin", style: "secondary"),
                ]),
            ])
        )
    }
}

// MARK: - Native SwiftUI Liquid Glass Renderer

@MainActor
struct NativeDeclarativeCardView: View {
    let document: DeclarativeCardDocument
    let accent: Color
    let primaryInk: Color
    let secondaryInk: Color
    let onAction: (String) -> Void

    @State private var toggleOverrides: [String: Bool] = [:]

    private static let maxRenderDepth = 8

    private var resolvedAccent: Color {
        if let hex = document.accentHex, let parsed = Color(xiaoyaHex: hex) {
            return parsed
        }
        return accent
    }

    var body: some View {
        XiaoyaWidgetCardShell(surface: .glass) {
            renderNode(document.root, depth: 0)
                .padding(16)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    private func renderNode(_ node: DeclarativeCardNode, depth: Int) -> AnyView {
        guard depth <= Self.maxRenderDepth else {
            return AnyView(EmptyView())
        }
        let activeAccent = resolvedAccent
        switch node {
        case let .vstack(spacing, alignment, children):
            let align: HorizontalAlignment = switch alignment {
            case "center": .center
            case "trailing": .trailing
            default: .leading
            }
            return AnyView(
                VStack(alignment: align, spacing: CGFloat(spacing ?? 8)) {
                    ForEach(Array(children.enumerated()), id: \.offset) { _, child in
                        renderNode(child, depth: depth + 1)
                    }
                }
            )

        case let .hstack(spacing, alignment, children):
            let align: VerticalAlignment = switch alignment {
            case "top": .top
            case "bottom": .bottom
            default: .center
            }
            return AnyView(
                HStack(alignment: align, spacing: CGFloat(spacing ?? 8)) {
                    ForEach(Array(children.enumerated()), id: \.offset) { _, child in
                        renderNode(child, depth: depth + 1)
                    }
                }
            )

        case .spacer:
            return AnyView(Spacer(minLength: 4))

        case .divider:
            return AnyView(Divider().opacity(0.45))

        case let .text(content, style, tone):
            let font: Font = switch style {
            case "metric": .system(size: 30, weight: .bold, design: .rounded)
            case "title": .system(size: 18, weight: .bold, design: .rounded)
            case "headline": .system(size: 15.5, weight: .semibold, design: .rounded)
            case "caption": .system(size: 13.5, weight: .medium)
            default: .system(size: 15, weight: .regular)
            }
            return AnyView(
                Text(content)
                    .font(font)
                    .foregroundStyle(resolveTone(tone, defaultColor: primaryInk))
                    .lineLimit(style == "caption" ? 2 : 1)
            )

        case let .badge(label, symbol, tone):
            let color = resolveTone(tone, defaultColor: activeAccent)
            return AnyView(
                HStack(spacing: 4) {
                    if let symbol, !symbol.isEmpty {
                        Image(systemName: symbol)
                            .font(.system(size: 13.5, weight: .semibold))
                    }
                    Text(label)
                        .font(.system(size: 13.5, weight: .semibold))
                }
                .foregroundStyle(color)
                .padding(.horizontal, 8)
                .padding(.vertical, 3.5)
                .background(color.opacity(0.16), in: Capsule())
            )

        case let .icon(symbol, size, tone):
            return AnyView(
                Image(systemName: symbol)
                    .font(.system(size: CGFloat(size ?? 15), weight: .semibold))
                    .foregroundStyle(resolveTone(tone, defaultColor: activeAccent))
            )

        case let .progress(value, total, style, label):
            let ratio = total > 0 ? min(1.0, max(0.0, value / total)) : 0.0
            if style == "ring" {
                return AnyView(
                    ZStack {
                        Circle()
                            .stroke(Color.primary.opacity(0.12), lineWidth: 5)
                        Circle()
                            .trim(from: 0, to: ratio)
                            .stroke(activeAccent, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                        if let label {
                            Text(label)
                                .font(.system(size: 13.5, weight: .bold, design: .monospaced))
                        }
                    }
                    .frame(width: 42, height: 42)
                )
            } else {
                return AnyView(
                    VStack(alignment: .leading, spacing: 4) {
                        if let label {
                            HStack {
                                Spacer()
                                Text(label)
                                    .font(.system(size: 13.5, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color.primary.opacity(0.12))
                                Capsule()
                                    .fill(activeAccent)
                                    .frame(width: geo.size.width * ratio)
                            }
                        }
                        .frame(height: 6)
                    }
                )
            }

        case let .chart(kind, points, unit):
            return AnyView(
                Chart(points) { point in
                    if kind == "line" {
                        LineMark(
                            x: .value("项", point.label),
                            y: .value(unit ?? "值", point.value)
                        )
                        .foregroundStyle(activeAccent)
                        .interpolationMethod(.catmullRom)

                        AreaMark(
                            x: .value("项", point.label),
                            y: .value(unit ?? "值", point.value)
                        )
                        .foregroundStyle(
                            LinearGradient(
                                colors: [activeAccent.opacity(0.32), activeAccent.opacity(0.02)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .interpolationMethod(.catmullRom)
                    } else {
                        BarMark(
                            x: .value("项", point.label),
                            y: .value(unit ?? "值", point.value)
                        )
                        .foregroundStyle(activeAccent.gradient)
                        .cornerRadius(4)
                    }
                }
                .chartYAxis(.hidden)
                .chartXAxis {
                    AxisMarks(values: .automatic) { _ in
                        AxisValueLabel()
                            .font(.system(size: 13.5, weight: .medium))
                    }
                }
                .frame(minHeight: 54, maxHeight: 96)
            )

        case let .button(label, symbol, actionId, style):
            let isPrimary = (style != "secondary")
            return AnyView(
                Button {
                    onAction(actionId)
                } label: {
                    HStack(spacing: 5) {
                        if let symbol, !symbol.isEmpty {
                            Image(systemName: symbol)
                                .font(.system(size: 14, weight: .semibold))
                        }
                        Text(label)
                            .font(.system(size: 15, weight: .semibold))
                    }
                    .frame(maxWidth: isPrimary ? .infinity : nil)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(
                        isPrimary ? activeAccent : primaryInk.opacity(0.08),
                        in: Capsule()
                    )
                    .foregroundStyle(isPrimary ? XiaoyaAccentContrast(activeAccent).onFill : primaryInk)
                }
                .buttonStyle(.plain)
                .xiaoyaPointerHover()
            )

        case let .toggle(label, isOn, actionId):
            let binding = Binding<Bool>(
                get: { toggleOverrides[actionId] ?? isOn },
                set: { next in
                    toggleOverrides[actionId] = next
                    onAction(actionId)
                }
            )
            return AnyView(
                Toggle(label, isOn: binding)
                    .toggleStyle(.switch)
                    .font(.system(size: 15, weight: .medium))
            )
        }
    }

    private func resolveTone(_ tone: String?, defaultColor: Color? = nil) -> Color {
        switch tone {
        case "secondary": return secondaryInk
        case "accent": return resolvedAccent
        case "success": return resolvedAccent
        case "warning": return XiaoyaPalette.statusAmber
        case "primary": return primaryInk
        default: return defaultColor ?? primaryInk
        }
    }
}
