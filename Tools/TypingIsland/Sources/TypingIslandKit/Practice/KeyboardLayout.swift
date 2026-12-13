enum Finger: String, CaseIterable, Sendable {
    case leftPinky, leftRing, leftMiddle, leftIndex, leftThumb
    case rightThumb, rightIndex, rightMiddle, rightRing, rightPinky

    var title: String {
        switch self {
        case .leftPinky: "左手小指"
        case .leftRing: "左手无名指"
        case .leftMiddle: "左手中指"
        case .leftIndex: "左手食指"
        case .leftThumb: "左手拇指"
        case .rightThumb: "右手拇指"
        case .rightIndex: "右手食指"
        case .rightMiddle: "右手中指"
        case .rightRing: "右手无名指"
        case .rightPinky: "右手小指"
        }
    }
}

enum KeyboardLayout {
    // macOS ANSI 虚拟键码，按键盘上的指法分区排列。忽略输入法、大小写和数字小键盘。
    private static let bindings: [UInt16: (Character, Finger)] = [
        0x12: ("1", .leftPinky),  0x0C: ("Q", .leftPinky),  0x00: ("A", .leftPinky),  0x06: ("Z", .leftPinky),
        0x13: ("2", .leftRing),   0x0D: ("W", .leftRing),   0x01: ("S", .leftRing),   0x07: ("X", .leftRing),
        0x14: ("3", .leftMiddle), 0x0E: ("E", .leftMiddle), 0x02: ("D", .leftMiddle), 0x08: ("C", .leftMiddle),
        0x15: ("4", .leftIndex),  0x0F: ("R", .leftIndex),  0x03: ("F", .leftIndex),  0x09: ("V", .leftIndex),
        0x17: ("5", .leftIndex),  0x11: ("T", .leftIndex),  0x05: ("G", .leftIndex),  0x0B: ("B", .leftIndex),
        0x16: ("6", .rightIndex), 0x10: ("Y", .rightIndex), 0x04: ("H", .rightIndex), 0x2D: ("N", .rightIndex),
        0x1A: ("7", .rightIndex), 0x20: ("U", .rightIndex), 0x26: ("J", .rightIndex), 0x2E: ("M", .rightIndex),
        0x1C: ("8", .rightMiddle), 0x22: ("I", .rightMiddle), 0x28: ("K", .rightMiddle),
        0x19: ("9", .rightRing),   0x1F: ("O", .rightRing),   0x25: ("L", .rightRing),
        0x1D: ("0", .rightPinky),  0x23: ("P", .rightPinky),  0x29: (";", .rightPinky),
        0x31: (" ", .rightThumb)
    ]

    private static let fingers = Dictionary(uniqueKeysWithValues: bindings.values)

    // 主键区其余可打印键只用于误按反馈，不加入课程或复习队列。
    private static let feedbackOnly: [UInt16: Character] = [
        0x32: "\u{60}", 0x1B: "-", 0x18: "=",
        0x21: "[", 0x1E: "]", 0x2A: "\\",
        0x27: "'", 0x2B: ",", 0x2F: ".", 0x2C: "/"
    ]

    static func key(for keyCode: UInt16) -> Character? {
        bindings[keyCode]?.0 ?? feedbackOnly[keyCode]
    }

    static func isInputKey(_ key: Character) -> Bool {
        supports(key) || feedbackOnly.values.contains(key)
    }

    /// 可作为目标键并提供指法的练习范围。
    static func supports(_ key: Character) -> Bool {
        fingers[key] != nil
    }

    /// 从实际键帽宽度得到示范视线。两食指中点为水平原点，越靠下的键越低头。
    static func gazeTargets(rows: [[(key: Character?, width: Double)]]) -> [Character: (x: Double, y: Double)] {
        var centers: [Character: (x: Double, y: Double)] = [:]
        for (row, caps) in rows.enumerated() {
            var x = 0.0
            for cap in caps {
                if let key = cap.key, supports(key) {
                    centers[key] = (x + cap.width / 2, -0.12 - Double(row) * 0.15)
                }
                x += cap.width
            }
        }
        guard let left = centers["F"], let right = centers["J"] else { return [:] }
        let middle = (left.x + right.x) / 2
        let span = max(1, centers.values.map { abs($0.x - middle) }.max() ?? 0)
        return centers.mapValues { (($0.x - middle) / span, $0.y) }
    }

    /// 仅供练习键使用。空格统一示范右手拇指。
    static func finger(for key: Character) -> Finger {
        guard let finger = fingers[key] else {
            preconditionFailure("没有为这个键位安排指法")
        }
        return finger
    }
}
