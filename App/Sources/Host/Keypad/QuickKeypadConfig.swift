import Foundation

// MARK: - USB HID Quick Keypad Configuration & Persistence

struct QuickKeypadKeyCode: Codable, Hashable, Sendable {
    /// USB HID Usage Page (7 = Keyboard/Keypad, 12 = Consumer Control / Volume Roller)
    let usagePage: UInt32
    /// USB HID Usage ID within `usagePage`
    let usage: UInt32

    static let enter = QuickKeypadKeyCode(usagePage: 7, usage: 0x28)
    static let kpEnter = QuickKeypadKeyCode(usagePage: 7, usage: 0x58)
    static let tab = QuickKeypadKeyCode(usagePage: 7, usage: 0x2B)
    static let key1 = QuickKeypadKeyCode(usagePage: 7, usage: 0x1E)
    static let key2 = QuickKeypadKeyCode(usagePage: 7, usage: 0x1F)
    static let key3 = QuickKeypadKeyCode(usagePage: 7, usage: 0x20)
    static let key4 = QuickKeypadKeyCode(usagePage: 7, usage: 0x21)
    static let key5 = QuickKeypadKeyCode(usagePage: 7, usage: 0x22)
    static let key6 = QuickKeypadKeyCode(usagePage: 7, usage: 0x23)
    static let key7 = QuickKeypadKeyCode(usagePage: 7, usage: 0x24)
    static let key8 = QuickKeypadKeyCode(usagePage: 7, usage: 0x25)
    static let key9 = QuickKeypadKeyCode(usagePage: 7, usage: 0x26)
    static let key0 = QuickKeypadKeyCode(usagePage: 7, usage: 0x27)
    static let volumeUp = QuickKeypadKeyCode(usagePage: 12, usage: 0xE9)
    static let volumeDown = QuickKeypadKeyCode(usagePage: 12, usage: 0xEA)
    static let volumeMute = QuickKeypadKeyCode(usagePage: 12, usage: 0xE2)

    var isConsumerControl: Bool { usagePage == 12 }

    var displayLabel: String {
        if usagePage == 12 {
            switch usage {
            case 0xE9: return "滚轮 ↑（音量+）"
            case 0xEA: return "滚轮 ↓（音量-）"
            case 0xE2: return "滚轮按下（静音）"
            case 0xCD: return "播放 / 暂停"
            case 0xB5: return "下一曲"
            case 0xB6: return "上一曲"
            default: return String(format: "媒体键 0x%02X", usage)
            }
        }
        guard usagePage == 7 else {
            return String(format: "HID %u:0x%02X", usagePage, usage)
        }
        switch usage {
        case 0x04...0x1D:
            let scalar = UnicodeScalar(65 + Int(usage - 0x04))!
            return String(Character(scalar))
        case 0x1E...0x26:
            return "\(usage - 0x1E + 1)"
        case 0x27: return "0"
        case 0x28: return "ENTER"
        case 0x29: return "ESC"
        case 0x2A: return "退格"
        case 0x2B: return "TAB"
        case 0x2C: return "空格"
        case 0x2D: return "-"
        case 0x2E: return "="
        case 0x3A...0x45:
            return "F\(usage - 0x3A + 1)"
        case 0x4F: return "摇杆 →"
        case 0x50: return "摇杆 ←"
        case 0x51: return "摇杆 ↓"
        case 0x52: return "摇杆 ↑"
        case 0x53: return "NumLock"
        case 0x54: return "KP /"
        case 0x55: return "KP *"
        case 0x56: return "KP -"
        case 0x57: return "KP +"
        case 0x58: return "KP ENTER"
        case 0x59...0x61:
            return "KP \(usage - 0x59 + 1)"
        case 0x62: return "KP 0"
        case 0x63: return "KP ."
        case 0xE0: return "左 Ctrl"
        case 0xE1: return "左 Shift"
        case 0xE2: return "左 Option"
        case 0xE3: return "左 Cmd"
        default:
            return String(format: "键 0x%02X", usage)
        }
    }
}

enum QuickKeypadAction: Codable, Equatable, Hashable, Sendable {
    case holdToAskHanzi
    case holdToTalkDabing
    case returnToDesktop
    case toggleFocusTimer
    case toggleLittleForest
    case openExamCrop
    case interactDabing
    case focusMinutesUp
    case focusMinutesDown
    case openAppSlot(Int)
    case openSpecificApp(appId: String, title: String)

    var isHoldAction: Bool {
        self == .holdToAskHanzi || self == .holdToTalkDabing
    }

    var displayName: String {
        switch self {
        case .holdToAskHanzi: return "按住语音问生字"
        case .holdToTalkDabing: return "按住和大饼说话"
        case .returnToDesktop: return "返回学习桌面"
        case .toggleFocusTimer: return "开始 / 暂停专注计时"
        case .toggleLittleForest: return "打开 / 关闭小树森林"
        case .openExamCrop: return "打开小芽作业台"
        case .interactDabing: return "和大饼打招呼互动"
        case .focusMinutesUp: return "专注时长 +5 分钟"
        case .focusMinutesDown: return "专注时长 -5 分钟"
        case let .openAppSlot(slot): return "启动第 \(slot) 个学习应用"
        case let .openSpecificApp(_, title): return "启动应用：\(title)"
        }
    }

    var iconName: String {
        switch self {
        case .holdToAskHanzi: return "mic.fill"
        case .holdToTalkDabing: return "waveform.circle.fill"
        case .returnToDesktop: return "house.fill"
        case .toggleFocusTimer: return "timer"
        case .toggleLittleForest: return "tree.fill"
        case .openExamCrop: return "crop"
        case .interactDabing: return "pawprint.fill"
        case .focusMinutesUp: return "plus.circle"
        case .focusMinutesDown: return "minus.circle"
        case .openAppSlot, .openSpecificApp: return "app.badge.fill"
        }
    }

    static var builtInChoices: [QuickKeypadAction] {
        [
            .holdToAskHanzi,
            .holdToTalkDabing,
            .returnToDesktop,
            .toggleFocusTimer,
            .toggleLittleForest,
            .openExamCrop,
            .interactDabing,
            .focusMinutesUp,
            .focusMinutesDown,
            .openAppSlot(1),
            .openAppSlot(2),
            .openAppSlot(3),
            .openAppSlot(4),
            .openAppSlot(5),
        ]
    }
}

struct QuickKeypadBinding: Codable, Identifiable, Equatable, Sendable {
    let id: UUID
    var key: QuickKeypadKeyCode
    var action: QuickKeypadAction

    init(id: UUID = UUID(), key: QuickKeypadKeyCode, action: QuickKeypadAction) {
        self.id = id
        self.key = key
        self.action = action
    }
}

struct QuickKeypadDeviceIdentifier: Codable, Equatable, Hashable, Sendable, Identifiable {
    let vendorID: Int
    let productID: Int
    let productName: String

    var id: String { "\(vendorID):\(productID)" }

    var hexSummary: String {
        String(format: "0x%04X:0x%04X", vendorID, productID)
    }

    func matches(vendorID: Int, productID: Int) -> Bool {
        self.vendorID == vendorID && self.productID == productID
    }
}

struct QuickKeypadConfiguration: Codable, Equatable, Sendable {
    var enabled: Bool
    var device: QuickKeypadDeviceIdentifier?
    /// When false (default), the K810 metal roller stays natively mapped to macOS system volume.
    /// When true, UsagePage 12 (Consumer Control) is also seized for Xiaoya actions (e.g. focus minutes +/-).
    var captureConsumerRoller: Bool
    var bindings: [QuickKeypadBinding]

    static func defaultK810Bindings(includeRoller: Bool = false) -> [QuickKeypadBinding] {
        var list: [QuickKeypadBinding] = [
            QuickKeypadBinding(key: .enter, action: .holdToAskHanzi),
            QuickKeypadBinding(key: .tab, action: .returnToDesktop),
            QuickKeypadBinding(key: .key1, action: .toggleFocusTimer),
            QuickKeypadBinding(key: .key2, action: .toggleLittleForest),
            QuickKeypadBinding(key: .key3, action: .openExamCrop),
            QuickKeypadBinding(key: .key4, action: .interactDabing),
            QuickKeypadBinding(key: .key5, action: .openAppSlot(1)),
            QuickKeypadBinding(key: .key6, action: .openAppSlot(2)),
            QuickKeypadBinding(key: .key7, action: .openAppSlot(3)),
            QuickKeypadBinding(key: .key8, action: .openAppSlot(4)),
            QuickKeypadBinding(key: .key9, action: .openAppSlot(5)),
        ]
        if includeRoller {
            list.append(contentsOf: [
                QuickKeypadBinding(key: .volumeUp, action: .focusMinutesUp),
                QuickKeypadBinding(key: .volumeDown, action: .focusMinutesDown),
                QuickKeypadBinding(key: .volumeMute, action: .toggleFocusTimer),
            ])
        }
        return list
    }

    static var defaultConfiguration: QuickKeypadConfiguration {
        QuickKeypadConfiguration(
            enabled: true,
            device: nil,
            captureConsumerRoller: false,
            bindings: defaultK810Bindings(includeRoller: false)
        )
    }
}

enum QuickKeypadConfigStore {
    static var fileURL: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support", isDirectory: true)
        return appSupport
            .appendingPathComponent("XiaoyaLauncher", isDirectory: true)
            .appendingPathComponent("keypad-bindings.json")
    }

    static func load() -> QuickKeypadConfiguration {
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode(QuickKeypadConfiguration.self, from: data) else {
            return .defaultConfiguration
        }
        return decoded
    }

    static func save(_ config: QuickKeypadConfiguration) {
        let url = fileURL
        let dir = url.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(config) {
            try? data.write(to: url, options: .atomic)
        }
    }
}
