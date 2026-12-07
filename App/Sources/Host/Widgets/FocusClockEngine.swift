import SwiftUI

// MARK: - Xiaomi Growth Native Focus Clock (小米成长同款专注时钟)

enum FocusClockState: Int, CaseIterable, Codable, Equatable, Sendable {
    case focus = 0
    case distracted = 1
    case interrupted = 2

    var label: String {
        switch self {
        case .focus: return "专注中"
        case .distracted: return "走神了"
        case .interrupted: return "等一下"
        }
    }

    var shortLabel: String {
        switch self {
        case .focus: return "专注"
        case .distracted: return "走神"
        case .interrupted: return "等一下"
        }
    }

    var arcColor: Color {
        switch self {
        case .focus: return Color(red: 0.063, green: 0.725, blue: 0.506)      // #10B981
        case .distracted: return Color(red: 0.961, green: 0.620, blue: 0.043) // #F59E0B
        case .interrupted: return Color(red: 0.055, green: 0.647, blue: 0.914) // #0EA5E9
        }
    }

    var rainbowColor: Color {
        switch self {
        case .focus: return Color(red: 0.063, green: 0.725, blue: 0.506)      // #10B981
        case .distracted: return Color(red: 0.961, green: 0.620, blue: 0.043) // #F59E0B
        case .interrupted: return Color(red: 0.220, green: 0.741, blue: 0.973) // #38BDF8
        }
    }

    var textColor: Color {
        switch self {
        case .focus: return Color(red: 0.043, green: 0.431, blue: 0.310)      // #0B6E4F
        case .distracted: return Color(red: 0.706, green: 0.325, blue: 0.035) // #B45309
        case .interrupted: return Color(red: 0.012, green: 0.412, blue: 0.631) // #0369A1
        }
    }

    var pillBackground: Color {
        switch self {
        case .focus: return Color(red: 0.886, green: 0.961, blue: 0.918)      // #E2F5EA
        case .distracted: return Color(red: 0.992, green: 0.941, blue: 0.847) // #FDF0D8
        case .interrupted: return Color(red: 0.906, green: 0.941, blue: 0.984) // #E7F0FB
        }
    }

    var pillBorder: Color {
        switch self {
        case .focus: return Color(red: 0.031, green: 0.482, blue: 0.345, opacity: 0.28)
        case .distracted: return Color(red: 0.706, green: 0.325, blue: 0.035, opacity: 0.28)
        case .interrupted: return Color(red: 0.012, green: 0.412, blue: 0.631, opacity: 0.28)
        }
    }
}

enum FocusClockPalette {
    static let ink = Color(red: 0.078, green: 0.208, blue: 0.176)         // #14352D
    static let inkSoft = Color(red: 0.122, green: 0.278, blue: 0.231)     // #1F473B
    static let muted = Color(red: 0.357, green: 0.455, blue: 0.412)       // #5B7469
    static let ctaStart = Color(red: 0.043, green: 0.541, blue: 0.384)    // #0B8A62
    static let ctaEnd = Color(red: 0.027, green: 0.424, blue: 0.302)      // #076C4D
    static let chipActiveBg = Color(red: 0.886, green: 0.949, blue: 0.910) // #E2F2E8
    static let chipActiveText = Color(red: 0.043, green: 0.431, blue: 0.310) // #0B6E4F
    static let inputBorder = Color(red: 0.604, green: 0.749, blue: 0.659) // #9ABFA8
    static let inputInvalid = Color(red: 0.671, green: 0.349, blue: 0.251) // #AB5940
    static let overtimeArc = Color(red: 0.839, green: 0.392, blue: 0.180) // #D6642E
    static let overtimeText = Color(red: 0.651, green: 0.275, blue: 0.145) // #A64625
    static let overtimeTrack = Color(red: 0.851, green: 0.467, blue: 0.024, opacity: 0.18)
    static let overtimeNoteBg = Color(red: 0.992, green: 0.941, blue: 0.847) // #FDF0D8
    static let overtimeNoteText = Color(red: 0.706, green: 0.325, blue: 0.035) // #B45309
}

enum FocusClockEngine {
    static func formatCountdown(remainingMs: Double) -> String {
        let totalSec = max(0, Int(ceil(remainingMs / 1000.0)))
        let mins = totalSec / 60
        let secs = totalSec % 60
        return String(format: "%02d:%02d", mins, secs)
    }

    static func formatOvertime(overtimeMs: Double) -> String {
        let totalSec = max(0, Int(floor(overtimeMs / 1000.0)))
        let mins = totalSec / 60
        let secs = totalSec % 60
        return String(format: "+%02d:%02d", mins, secs)
    }

    static func formatDurationMMSS(_ ms: Double) -> String {
        let totalSec = max(0, Int(floor(ms / 1000.0)))
        let mins = totalSec / 60
        let secs = totalSec % 60
        return String(format: "%02d:%02d", mins, secs)
    }

    static func formatDurationChinese(_ ms: Double) -> String {
        let totalSec = max(0, Int(round(ms / 1000.0)))
        let mins = totalSec / 60
        let secs = totalSec % 60
        if mins == 0 {
            return "\(secs) 秒"
        }
        if secs == 0 {
            return "\(mins) 分"
        }
        return "\(mins) 分 \(secs) 秒"
    }

    static func praiseMessage(for totals: FocusSessionTotals, energyCells: Int) -> String {
        let pct = totals.focusPercent
        if totals.totalMs < 30_000 {
            return "热身完成！下一次试着多坚持几分钟，就能收获满满的能量格啦～"
        }
        if pct >= 85 {
            return "太稳啦！有效专注高达 \(pct)%，收获 \(energyCells) 格能量，继续保持这个节奏！"
        }
        if pct >= 65 {
            return "很棒的自我觉察！走神时能及时发现并拉回专注，就是超厉害的成长！"
        }
        return "坚持完这一轮已经很不错啦！下次可以先设个短一点的时长，慢慢进入状态～"
    }
}

struct NativeTimerFocusRequest: Equatable, Sendable {
    let id: UUID
    let title: String
    let minutes: Int?

    init(id: UUID = UUID(), title: String, minutes: Int? = nil) {
        self.id = id
        self.title = title
        self.minutes = minutes
    }
}
