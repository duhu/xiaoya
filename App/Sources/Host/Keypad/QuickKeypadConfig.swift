import Foundation
import XiaoyaPlatform

// MARK: - Keyboard & Keypad Shortcut Configuration & Persistence

struct QuickKeypadModifierFlags: OptionSet, Codable, Hashable, Sendable {
    let rawValue: UInt32

    static let control = QuickKeypadModifierFlags(rawValue: 1 << 0)
    static let option  = QuickKeypadModifierFlags(rawValue: 1 << 1)
    static let shift   = QuickKeypadModifierFlags(rawValue: 1 << 2)
    static let command = QuickKeypadModifierFlags(rawValue: 1 << 3)

    var symbolPrefix: String {
        var out = ""
        if contains(.control) { out += "⌃" }
        if contains(.option)  { out += "⌥" }
        if contains(.shift)   { out += "⇧" }
        if contains(.command) { out += "⌘" }
        return out
    }
}

struct QuickKeypadKeyCode: Codable, Hashable, Sendable {
    /// USB HID Usage Page (7 = Keyboard/Keypad, 12 = Consumer Control / Volume Roller)
    let usagePage: UInt32
    /// USB HID Usage ID within `usagePage`
    let usage: UInt32
    /// Optional modifier bitmask (QuickKeypadModifierFlags.rawValue). Defaults to 0 for single-key bindings.
    let modifiers: UInt32

    init(usagePage: UInt32, usage: UInt32, modifiers: UInt32 = 0) {
        self.usagePage = usagePage
        self.usage = usage
        self.modifiers = modifiers
    }

    init(usagePage: UInt32, usage: UInt32, modifierFlags: QuickKeypadModifierFlags) {
        self.usagePage = usagePage
        self.usage = usage
        self.modifiers = modifierFlags.rawValue
    }

    private enum CodingKeys: String, CodingKey {
        case usagePage, usage, modifiers
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        usagePage = try container.decode(UInt32.self, forKey: .usagePage)
        usage = try container.decode(UInt32.self, forKey: .usage)
        modifiers = try container.decodeIfPresent(UInt32.self, forKey: .modifiers) ?? 0
    }

    static let enter = QuickKeypadKeyCode(usagePage: 7, usage: 0x28)
    static let kpEnter = QuickKeypadKeyCode(usagePage: 7, usage: 0x58)
    static let tab = QuickKeypadKeyCode(usagePage: 7, usage: 0x2B)
    static let space = QuickKeypadKeyCode(usagePage: 7, usage: 0x2C)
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
    static let keyH = QuickKeypadKeyCode(usagePage: 7, usage: 0x0B)
    static let volumeUp = QuickKeypadKeyCode(usagePage: 12, usage: 0xE9)
    static let volumeDown = QuickKeypadKeyCode(usagePage: 12, usage: 0xEA)
    static let volumeMute = QuickKeypadKeyCode(usagePage: 12, usage: 0xE2)

    var isConsumerControl: Bool { usagePage == 12 }
    var modifierFlags: QuickKeypadModifierFlags { QuickKeypadModifierFlags(rawValue: modifiers) }

    /// True for bare alphanumeric / typing keys without Command/Option/Control modifiers.
    /// Used in shared all-keyboards mode to avoid hijacking normal text input.
    var isBareTypingKey: Bool {
        guard usagePage == 7 else { return false }
        let nonShift = modifierFlags.subtracting(.shift)
        guard nonShift.isEmpty else { return false }
        switch usage {
        case 0x04...0x28, 0x2A...0x38:
            return true
        default:
            return false
        }
    }

    var baseKeyLabel: String {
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
        case 0x2F: return "["
        case 0x30: return "]"
        case 0x31: return "\\"
        case 0x33: return ";"
        case 0x34: return "'"
        case 0x35: return "`"
        case 0x36: return ","
        case 0x37: return "."
        case 0x38: return "/"
        case 0x3A...0x45:
            return "F\(usage - 0x3A + 1)"
        case 0x4F: return "方向 →"
        case 0x50: return "方向 ←"
        case 0x51: return "方向 ↓"
        case 0x52: return "方向 ↑"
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
        case 0x68...0x73:
            return "F\(usage - 0x68 + 13)"
        case 0xE0: return "左 Ctrl"
        case 0xE1: return "左 Shift"
        case 0xE2: return "左 Option"
        case 0xE3: return "左 Cmd"
        case 0xE4: return "右 Ctrl"
        case 0xE5: return "右 Shift"
        case 0xE6: return "右 Option"
        case 0xE7: return "右 Cmd"
        default:
            return String(format: "键 0x%02X", usage)
        }
    }

    var displayLabel: String {
        let prefix = modifierFlags.symbolPrefix
        if prefix.isEmpty {
            return baseKeyLabel
        }
        return "\(prefix) \(baseKeyLabel)"
    }

    /// Converts macOS `NSEvent.keyCode` (Carbon virtual keycode) to USB HID Usage Page 7 Usage ID.
    static func hidUsage(fromMacVirtualKeyCode keyCode: UInt16) -> UInt32? {
        switch keyCode {
        case 0x00: return 0x04 // A
        case 0x0B: return 0x05 // B
        case 0x08: return 0x06 // C
        case 0x02: return 0x07 // D
        case 0x0E: return 0x08 // E
        case 0x03: return 0x09 // F
        case 0x05: return 0x0A // G
        case 0x04: return 0x0B // H
        case 0x22: return 0x0C // I
        case 0x26: return 0x0D // J
        case 0x28: return 0x0E // K
        case 0x25: return 0x0F // L
        case 0x2E: return 0x10 // M
        case 0x2D: return 0x11 // N
        case 0x1F: return 0x12 // O
        case 0x23: return 0x13 // P
        case 0x0C: return 0x14 // Q
        case 0x0F: return 0x15 // R
        case 0x01: return 0x16 // S
        case 0x11: return 0x17 // T
        case 0x20: return 0x18 // U
        case 0x09: return 0x19 // V
        case 0x0D: return 0x1A // W
        case 0x07: return 0x1B // X
        case 0x10: return 0x1C // Y
        case 0x06: return 0x1D // Z
        case 0x12: return 0x1E // 1
        case 0x13: return 0x1F // 2
        case 0x14: return 0x20 // 3
        case 0x15: return 0x21 // 4
        case 0x17: return 0x22 // 5
        case 0x16: return 0x23 // 6
        case 0x1A: return 0x24 // 7
        case 0x1C: return 0x25 // 8
        case 0x19: return 0x26 // 9
        case 0x1D: return 0x27 // 0
        case 0x24: return 0x28 // Return
        case 0x35: return 0x29 // Escape
        case 0x33: return 0x2A // Delete
        case 0x30: return 0x2B // Tab
        case 0x31: return 0x2C // Space
        case 0x1B: return 0x2D // -
        case 0x18: return 0x2E // =
        case 0x21: return 0x2F // [
        case 0x1E: return 0x30 // ]
        case 0x2A: return 0x31 // \
        case 0x29: return 0x33 // ;
        case 0x27: return 0x34 // '
        case 0x32: return 0x35 // `
        case 0x2B: return 0x36 // ,
        case 0x2F: return 0x37 // .
        case 0x2C: return 0x38 // /
        case 0x7A: return 0x3A // F1
        case 0x78: return 0x3B // F2
        case 0x63: return 0x3C // F3
        case 0x76: return 0x3D // F4
        case 0x60: return 0x3E // F5
        case 0x61: return 0x3F // F6
        case 0x62: return 0x40 // F7
        case 0x64: return 0x41 // F8
        case 0x65: return 0x42 // F9
        case 0x6D: return 0x43 // F10
        case 0x67: return 0x44 // F11
        case 0x6F: return 0x45 // F12
        case 0x7C: return 0x4F // Right
        case 0x7B: return 0x50 // Left
        case 0x7D: return 0x51 // Down
        case 0x7E: return 0x52 // Up
        case 0x4B: return 0x54 // KP /
        case 0x43: return 0x55 // KP *
        case 0x4E: return 0x56 // KP -
        case 0x45: return 0x57 // KP +
        case 0x4C: return 0x58 // KP Enter
        case 0x53: return 0x59 // KP 1
        case 0x54: return 0x5A // KP 2
        case 0x55: return 0x5B // KP 3
        case 0x56: return 0x5C // KP 4
        case 0x57: return 0x5D // KP 5
        case 0x58: return 0x5E // KP 6
        case 0x59: return 0x5F // KP 7
        case 0x5B: return 0x60 // KP 8
        case 0x5C: return 0x61 // KP 9
        case 0x52: return 0x62 // KP 0
        case 0x41: return 0x63 // KP .
        default: return nil
        }
    }
}

enum QuickKeypadActionCategory: String, CaseIterable, Identifiable {
    case global
    case focus
    case tools
    case apps

    var id: String { rawValue }

    var title: String {
        switch self {
        case .global: return "全局与语音"
        case .focus: return "专注与时钟"
        case .tools: return "学习工具与成长"
        case .apps: return "学习应用启动"
        }
    }
}

enum QuickKeypadAction: Codable, Equatable, Hashable, Sendable {
    // Global & Voice
    case holdToTalkDabing
    case holdToAskHanzi
    case returnToDesktop
    case interactDabing
    // Focus & Clock
    case toggleFocusTimer
    case finishFocusSession
    case toggleImmersiveFocus
    case toggleStandbyClock
    case focusMinutesUp
    case focusMinutesDown
    // Learning Tools & Growth
    case toggleHanziHelper
    case toggleChineseStudy
    case openExamCrop
    case toggleCastReceiver
    case toggleLittleForest
    case toggleFootprints
    // App Launch
    case openAppSlot(Int)
    case openSpecificApp(appId: String, title: String)

    var isHoldAction: Bool {
        self == .holdToAskHanzi || self == .holdToTalkDabing
    }

    var category: QuickKeypadActionCategory {
        switch self {
        case .holdToTalkDabing, .holdToAskHanzi, .returnToDesktop, .interactDabing:
            return .global
        case .toggleFocusTimer, .finishFocusSession, .toggleImmersiveFocus, .toggleStandbyClock, .focusMinutesUp, .focusMinutesDown:
            return .focus
        case .toggleHanziHelper, .toggleChineseStudy, .openExamCrop, .toggleCastReceiver, .toggleLittleForest, .toggleFootprints:
            return .tools
        case .openAppSlot, .openSpecificApp:
            return .apps
        }
    }

    var displayName: String {
        switch self {
        case .holdToTalkDabing: return "按住和大饼说话"
        case .holdToAskHanzi: return "按住语音问生字"
        case .returnToDesktop: return "返回学习桌面"
        case .interactDabing: return "和大饼打招呼互动"
        case .toggleFocusTimer: return "开始 / 暂停专注计时"
        case .finishFocusSession: return "结束本轮专注并复盘"
        case .toggleImmersiveFocus: return "展开 / 收起全屏沉浸专注"
        case .toggleStandbyClock: return "打开 / 关闭暗场待机时钟"
        case .focusMinutesUp: return "专注时长 +5 分钟"
        case .focusMinutesDown: return "专注时长 -5 分钟"
        case .toggleHanziHelper: return "打开 / 关闭「问生字」"
        case .toggleChineseStudy: return "打开 / 关闭「字词默写」"
        case .openExamCrop: return "打开小芽作业台"
        case .toggleCastReceiver: return "打开 / 关闭「无线投屏」"
        case .toggleLittleForest: return "打开 / 关闭小树森林"
        case .toggleFootprints: return "打开 / 关闭成长足迹"
        case let .openAppSlot(slot): return "启动第 \(slot) 个学习应用"
        case let .openSpecificApp(_, title): return "启动应用：\(title)"
        }
    }

    var iconName: String {
        switch self {
        case .holdToTalkDabing: return "waveform.circle.fill"
        case .holdToAskHanzi: return "mic.fill"
        case .returnToDesktop: return "house.fill"
        case .interactDabing: return "pawprint.fill"
        case .toggleFocusTimer: return "timer"
        case .finishFocusSession: return "checkmark.circle.fill"
        case .toggleImmersiveFocus: return "arrow.up.left.and.arrow.down.right"
        case .toggleStandbyClock: return "moon.stars.fill"
        case .focusMinutesUp: return "plus.circle"
        case .focusMinutesDown: return "minus.circle"
        case .toggleHanziHelper: return "character.book.closed.fill"
        case .toggleChineseStudy: return "pencil.and.outline"
        case .openExamCrop: return "crop"
        case .toggleCastReceiver: return "airplayvideo"
        case .toggleLittleForest: return "tree.fill"
        case .toggleFootprints: return "chart.line.uptrend.xyaxis"
        case .openAppSlot, .openSpecificApp: return "app.badge.fill"
        }
    }

    static func choices(in category: QuickKeypadActionCategory, availableApps: [QuickKeypadAppOption] = []) -> [QuickKeypadAction] {
        switch category {
        case .global:
            return [.holdToTalkDabing, .holdToAskHanzi, .returnToDesktop, .interactDabing]
        case .focus:
            return [.toggleFocusTimer, .finishFocusSession, .toggleImmersiveFocus, .toggleStandbyClock, .focusMinutesUp, .focusMinutesDown]
        case .tools:
            return [.toggleHanziHelper, .toggleChineseStudy, .openExamCrop, .toggleCastReceiver, .toggleLittleForest, .toggleFootprints]
        case .apps:
            var list: [QuickKeypadAction] = (1...5).map { .openAppSlot($0) }
            for app in availableApps {
                list.append(.openSpecificApp(appId: app.appId, title: app.title))
            }
            return list
        }
    }

    static var builtInChoices: [QuickKeypadAction] {
        QuickKeypadActionCategory.allCases.flatMap { choices(in: $0) }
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
    let isBuiltIn: Bool

    init(vendorID: Int, productID: Int, productName: String, isBuiltIn: Bool = false) {
        self.vendorID = vendorID
        self.productID = productID
        self.productName = productName
        self.isBuiltIn = isBuiltIn
    }

    private enum CodingKeys: String, CodingKey {
        case vendorID, productID, productName, isBuiltIn
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        vendorID = try container.decode(Int.self, forKey: .vendorID)
        productID = try container.decode(Int.self, forKey: .productID)
        productName = try container.decode(String.self, forKey: .productName)
        isBuiltIn = try container.decodeIfPresent(Bool.self, forKey: .isBuiltIn) ?? false
    }

    var id: String { "\(vendorID):\(productID):\(isBuiltIn ? "b" : "e")" }

    var hexSummary: String {
        if isBuiltIn {
            return "内置键盘"
        }
        return String(format: "0x%04X:0x%04X", vendorID, productID)
    }

    func matches(vendorID: Int, productID: Int) -> Bool {
        self.vendorID == vendorID && self.productID == productID
    }
}

struct QuickKeypadConfiguration: Codable, Equatable, Sendable {
    var enabled: Bool
    /// When `nil` (default), shortcuts work freely across all connected & paired keyboards
    /// (built-in, Bluetooth, or USB) in non-seizing shared mode.
    /// When set to a specific external device, only that keypad triggers shortcuts (exclusive seize if supported).
    var device: QuickKeypadDeviceIdentifier?
    /// When false (default), media/volume roller stays mapped to macOS system volume.
    /// When true, UsagePage 12 (Consumer Control) is also captured for Xiaoya actions.
    var captureConsumerRoller: Bool
    var bindings: [QuickKeypadBinding]

    /// Safe default shortcuts for all-keyboards mode (Option-modified so normal typing is never intercepted).
    static func defaultUniversalBindings() -> [QuickKeypadBinding] {
        [
            QuickKeypadBinding(key: QuickKeypadKeyCode(usagePage: 7, usage: 0x2C, modifierFlags: .option), action: .holdToTalkDabing),
            QuickKeypadBinding(key: QuickKeypadKeyCode(usagePage: 7, usage: 0x0B, modifierFlags: .option), action: .holdToAskHanzi),
            QuickKeypadBinding(key: QuickKeypadKeyCode(usagePage: 7, usage: 0x1E, modifierFlags: .option), action: .toggleFocusTimer),
            QuickKeypadBinding(key: QuickKeypadKeyCode(usagePage: 7, usage: 0x1F, modifierFlags: .option), action: .toggleLittleForest),
            QuickKeypadBinding(key: QuickKeypadKeyCode(usagePage: 7, usage: 0x20, modifierFlags: .option), action: .openExamCrop),
            QuickKeypadBinding(key: QuickKeypadKeyCode(usagePage: 7, usage: 0x21, modifierFlags: .option), action: .interactDabing),
        ]
    }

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
            bindings: defaultUniversalBindings()
        )
    }

    /// Detects legacy untouched K810 bare-key defaults stored when no device was bound.
    var isLegacyUnboundK810Default: Bool {
        guard device == nil else { return false }
        let legacyKeys: Set<QuickKeypadKeyCode> = [
            .enter, .tab, .key1, .key2, .key3, .key4, .key5, .key6, .key7, .key8, .key9,
        ]
        let currentKeys = Set(bindings.map(\.key).filter { !$0.isConsumerControl })
        return currentKeys == legacyKeys
    }
}

enum QuickKeypadConfigStore {
    static var fileURL: URL {
        XiaoyaAppEnvironment.userDataDirectory
            .appendingPathComponent("keypad-bindings.json")
    }

    static func load() -> QuickKeypadConfiguration {
        guard let data = try? Data(contentsOf: fileURL),
              var decoded = try? JSONDecoder().decode(QuickKeypadConfiguration.self, from: data) else {
            return .defaultConfiguration
        }
        if decoded.isLegacyUnboundK810Default {
            decoded.bindings = QuickKeypadConfiguration.defaultUniversalBindings()
            save(decoded)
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
