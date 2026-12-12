import SwiftUI

// MARK: - Xiaomi Growth Native Focus Clock (小米成长同款专注时钟)

enum FocusTimerMode: String, CaseIterable, Codable, Equatable, Sendable {
    case countdown = "countdown"
    case countUp = "countUp"
    case alarm = "alarm"

    var label: String {
        switch self {
        case .countdown: return "倒计时"
        case .countUp: return "正计时"
        case .alarm: return "闹钟"
        }
    }

    init(persistedMode: String) {
        switch persistedMode.lowercased() {
        case "countup", "stopwatch", "up":
            self = .countUp
        case "alarm":
            self = .alarm
        default:
            self = .countdown
        }
    }
}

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

    // MARK: - Immersive Dark-Field Tokens (Ultra-Restrained Low-Luminance Palette)

    var immersiveDigitColor: Color {
        switch self {
        case .focus:
            return Color(red: 0.91, green: 0.91, blue: 0.89).opacity(0.86)
        case .distracted:
            return Color(red: 0.94, green: 0.82, blue: 0.64).opacity(0.68)
        case .interrupted:
            return Color(red: 0.75, green: 0.83, blue: 0.91).opacity(0.54)
        }
    }

    var immersiveDotColor: Color {
        switch self {
        case .focus:
            return Color(red: 0.64, green: 0.84, blue: 0.76)
        case .distracted:
            return Color(red: 0.95, green: 0.72, blue: 0.34)
        case .interrupted:
            return Color(red: 0.50, green: 0.76, blue: 0.92)
        }
    }

    var immersiveAmbientGlowColor: Color {
        switch self {
        case .focus:
            return Color(red: 0.12, green: 0.44, blue: 0.36).opacity(0.34)
        case .distracted:
            return Color(red: 0.58, green: 0.35, blue: 0.10).opacity(0.38)
        case .interrupted:
            return Color(red: 0.14, green: 0.34, blue: 0.56).opacity(0.30)
        }
    }

    var immersiveProgressColor: Color {
        switch self {
        case .focus:
            return Color(red: 0.64, green: 0.84, blue: 0.76).opacity(0.36)
        case .distracted:
            return Color(red: 0.94, green: 0.70, blue: 0.34).opacity(0.34)
        case .interrupted:
            return Color(red: 0.50, green: 0.76, blue: 0.92).opacity(0.30)
        }
    }
}

enum FocusClockPalette {
    static let ink = Color(red: 0.078, green: 0.208, blue: 0.176)         // #14352D
    static let inkSoft = Color(red: 0.122, green: 0.278, blue: 0.231)     // #1F473B
    static let muted = Color(red: 0.255, green: 0.355, blue: 0.318)       // #415B51 (60cm high-contrast)
    static let ctaStart = Color(red: 0.043, green: 0.541, blue: 0.384)    // #0B8A62
    static let ctaEnd = Color(red: 0.027, green: 0.424, blue: 0.302)      // #076C4D
    static let chipActiveBg = Color(red: 0.886, green: 0.949, blue: 0.910) // #E2F2E8
    static let chipActiveText = Color(red: 0.043, green: 0.431, blue: 0.310) // #0B6E4F
    static let inputBorder = Color(red: 0.604, green: 0.749, blue: 0.659) // #9ABFA8
    static let inputInvalid = Color(red: 0.671, green: 0.349, blue: 0.251) // #AB5940
    static let overtimeArc = Color(red: 0.020, green: 0.588, blue: 0.412)    // #059669
    static let overtimeText = Color(red: 0.016, green: 0.471, blue: 0.341)   // #047857
    static let overtimeTrack = Color(red: 0.063, green: 0.725, blue: 0.506, opacity: 0.18)
    static let overtimeNoteBg = Color(red: 0.863, green: 0.969, blue: 0.914) // #DCF7E9
    static let overtimeNoteText = Color(red: 0.024, green: 0.451, blue: 0.322) // #067352

    // Immersive dark-field overtime tokens
    static let immersiveBackdrop = Color(red: 0.022, green: 0.026, blue: 0.031)
    static let immersiveOvertimeDigit = Color(red: 0.52, green: 0.91, blue: 0.72).opacity(0.90)
    static let immersiveOvertimeDot = Color(red: 0.30, green: 0.85, blue: 0.60)
    static let immersiveOvertimeGlow = Color(red: 0.08, green: 0.46, blue: 0.30).opacity(0.42)
    static let immersiveOvertimeProgress = Color(red: 0.30, green: 0.85, blue: 0.60).opacity(0.50)

    // Rest mode tokens (calm mist-sky teal, clearly distinct from focus/overtime green and distracted amber)
    static let restAccent = Color(red: 0.145, green: 0.525, blue: 0.655)       // #2586A7
    static let restText = Color(red: 0.075, green: 0.365, blue: 0.475)         // #135D79
    static let restPillBg = Color(red: 0.894, green: 0.957, blue: 0.976)       // #E4F4F9
    static let restPillBorder = Color(red: 0.145, green: 0.525, blue: 0.655, opacity: 0.28)
    static let immersiveRestDigit = Color(red: 0.85, green: 0.92, blue: 0.95).opacity(0.86)
    static let immersiveRestDot = Color(red: 0.54, green: 0.80, blue: 0.88)
    static let immersiveRestGlow = Color(red: 0.12, green: 0.36, blue: 0.48).opacity(0.36)
    static let immersiveRestProgress = Color(red: 0.54, green: 0.80, blue: 0.88).opacity(0.40)
}

struct FocusClockDigits: Equatable, Sendable {
    let prefix: String
    let hours: String?
    let minutes: String
    let seconds: String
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

    static func formatCountUp(elapsedMs: Double) -> String {
        let totalSec = max(0, Int(floor(elapsedMs / 1000.0)))
        let hours = totalSec / 3600
        let mins = (totalSec % 3600) / 60
        let secs = totalSec % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, mins, secs)
        }
        return String(format: "%02d:%02d", mins, secs)
    }

    static func splitCountdown(remainingMs: Double) -> FocusClockDigits {
        let totalSec = max(0, Int(ceil(remainingMs / 1000.0)))
        return FocusClockDigits(
            prefix: "",
            hours: nil,
            minutes: String(format: "%02d", totalSec / 60),
            seconds: String(format: "%02d", totalSec % 60)
        )
    }

    static func splitOvertime(overtimeMs: Double) -> FocusClockDigits {
        let totalSec = max(0, Int(floor(overtimeMs / 1000.0)))
        return FocusClockDigits(
            prefix: "+",
            hours: nil,
            minutes: String(format: "%02d", totalSec / 60),
            seconds: String(format: "%02d", totalSec % 60)
        )
    }

    static func splitCountUp(elapsedMs: Double) -> FocusClockDigits {
        let totalSec = max(0, Int(floor(elapsedMs / 1000.0)))
        let hours = totalSec / 3600
        let mins = (totalSec % 3600) / 60
        let secs = totalSec % 60
        return FocusClockDigits(
            prefix: "",
            hours: hours > 0 ? String(hours) : nil,
            minutes: String(format: "%02d", mins),
            seconds: String(format: "%02d", secs)
        )
    }

    static func formatDurationMMSS(_ ms: Double) -> String {
        let totalSec = max(0, Int(floor(ms / 1000.0)))
        let mins = totalSec / 60
        let secs = totalSec % 60
        return String(format: "%02d:%02d", mins, secs)
    }

    static func formatChineseDate(_ date: Date, wideWeekday: Bool = true) -> String {
        let comps = Calendar.current.dateComponents([.month, .day, .weekday], from: date)
        let month = comps.month ?? 1
        let day = comps.day ?? 1
        let weekdayNames = ["日", "一", "二", "三", "四", "五", "六"]
        let idx = max(1, min(7, comps.weekday ?? 1)) - 1
        let prefix = wideWeekday ? "星期" : "周"
        return "\(month)月\(day)日 \(prefix)\(weekdayNames[idx])"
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
