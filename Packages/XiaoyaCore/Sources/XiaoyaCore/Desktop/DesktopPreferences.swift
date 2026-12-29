import Foundation

public struct DesktopDockConfig: Codable, Sendable, Equatable {
    public enum Size: String, Codable, Sendable {
        case compact, normal, large
    }

    public let size: Size
    public let showQuickActions: Bool
    public let pinnedAppIds: [String]?

    public init(size: Size = .normal, showQuickActions: Bool = true, pinnedAppIds: [String]? = nil) {
        self.size = size
        self.showQuickActions = showQuickActions
        self.pinnedAppIds = pinnedAppIds
    }

    private enum CodingKeys: String, CodingKey {
        case size, showQuickActions, pinnedAppIds
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(size, forKey: .size)
        try container.encode(showQuickActions, forKey: .showQuickActions)
        try container.encode(pinnedAppIds, forKey: .pinnedAppIds)
    }

    public static func from(json: JSONValue) -> Self? {
        guard let fields = json.objectValue,
              let rawSize = fields["size"]?.stringValue,
              let size = Size(rawValue: rawSize),
              case let .bool(actions) = fields["showQuickActions"] else { return nil }
        let ids: [String]?
        switch fields["pinnedAppIds"] {
        case .null:
            ids = nil
        case let .array(values):
            let strings = values.compactMap(\.stringValue)
            guard strings.count == values.count else { return nil }
            ids = strings
        default:
            return nil
        }
        let config = DesktopDockConfig(size: size, showQuickActions: actions, pinnedAppIds: ids)
        return config.isValid ? config : nil
    }

    public static func isValidAppId(_ id: String) -> Bool {
        guard (2...63).contains(id.count) else { return false }
        guard let first = id.first, first.isASCII && (first.isLowercase || first.isNumber) else {
            return false
        }
        return id.allSatisfy { ch in
            ch.isASCII && (ch.isLowercase || ch.isNumber || ch == "-")
        }
    }

    public var isValid: Bool {
        guard let ids = pinnedAppIds else { return true }
        return Set(ids).count == ids.count && ids.allSatisfy(Self.isValidAppId)
    }

    public var jsonValue: JSONValue {
        .object([
            "size": .string(size.rawValue),
            "showQuickActions": .bool(showQuickActions),
            "pinnedAppIds": pinnedAppIds.map { .array($0.map(JSONValue.string)) } ?? .null,
        ])
    }
}

public enum DesktopPreferenceError: LocalizedError, Equatable {
    case editingDisabled
    case conflict
    case invalid

    public var errorDescription: String? {
        switch self {
        case .editingDisabled: "家长已关闭桌面编辑，草稿已保留。"
        case .conflict: "桌面收到新配置，草稿已保留。"
        case .invalid: "这一份桌面偏好无法同步，请检查布局与程序坞。"
        }
    }
}
