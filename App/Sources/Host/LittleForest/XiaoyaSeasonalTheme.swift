import Foundation
import SwiftUI

/// Active festival resolved from either the calendar date or explicit user preview mode.
enum XiaoyaActiveFestival: String, Equatable, Sendable {
    case none
    case christmas
    case newYear
    case springFestival

    var displayName: String {
        switch self {
        case .none: return "平时"
        case .christmas: return "圣诞季"
        case .newYear: return "元旦跨年"
        case .springFestival: return "新春贺岁"
        }
    }

    var symbol: String {
        switch self {
        case .none: return "sun.max"
        case .christmas: return "snowflake"
        case .newYear: return "party.popper"
        case .springFestival: return "flame"
        }
    }
}

/// Seasonal atmosphere mode shared across Little Forest, desktop potted tree, and Dabing pet.
/// - `auto`: Automatically enables Christmas (Dec 18–27), New Year's Day (Dec 28–Jan 5),
///   and Spring Festival (Lunar Dec 23 – Lunar Jan 15) without needing a release.
/// - `newYear` / `springFestival` / `christmas`: Forces that festival preview on anytime.
/// - `off`: Forces everyday scenery on.
enum XiaoyaSeasonalMode: String, CaseIterable, Identifiable, Sendable {
    case auto
    case newYear
    case springFestival
    case christmas
    case off

    var id: String { rawValue }

    var shortLabel: String {
        switch self {
        case .auto: return "自动节日"
        case .newYear: return "元旦预览"
        case .springFestival: return "春节预览"
        case .christmas: return "圣诞预览"
        case .off: return "平时画面"
        }
    }

    var symbol: String {
        switch self {
        case .auto: return "sparkles"
        case .newYear: return "party.popper"
        case .springFestival: return "flame"
        case .christmas: return "snowflake"
        case .off: return "sun.max"
        }
    }

    var next: XiaoyaSeasonalMode {
        switch self {
        case .auto: return .newYear
        case .newYear: return .springFestival
        case .springFestival: return .christmas
        case .christmas: return .off
        case .off: return .auto
        }
    }
}

@MainActor
final class XiaoyaSeasonalTheme: ObservableObject {
    static let shared = XiaoyaSeasonalTheme()

    private static let defaultsKey = "xiaoya.seasonalThemeMode.v1"

    @Published var mode: XiaoyaSeasonalMode {
        didSet {
            UserDefaults.standard.set(mode.rawValue, forKey: Self.defaultsKey)
        }
    }

    private init() {
        let raw = UserDefaults.standard.string(forKey: Self.defaultsKey)
        self.mode = raw.flatMap(XiaoyaSeasonalMode.init(rawValue:)) ?? .auto
    }

    var activeFestival: XiaoyaActiveFestival {
        Self.resolveFestival(mode: mode, date: Date()).festival
    }

    var isFestivalPeak: Bool {
        Self.resolveFestival(mode: mode, date: Date()).peak
    }

    var isFestiveSeason: Bool {
        activeFestival != .none
    }

    /// True during Christmas week (Dec 18 – Dec 27) or when Christmas preview mode is enabled.
    var isChristmasSeason: Bool {
        activeFestival == .christmas
    }

    /// True on Christmas Eve / Christmas Day (Dec 24 – Dec 25) or when Christmas preview mode is enabled.
    var isChristmasPeak: Bool {
        let resolved = Self.resolveFestival(mode: mode, date: Date())
        return resolved.festival == .christmas && resolved.peak
    }

    /// True during New Year week (Dec 28 – Jan 5) or when New Year preview mode is enabled.
    var isNewYearSeason: Bool {
        activeFestival == .newYear
    }

    /// True during Spring Festival (Lunar Dec 23 – Lunar Jan 15) or when Spring Festival preview mode is enabled.
    var isSpringFestivalSeason: Bool {
        activeFestival == .springFestival
    }

    var badgeLabel: String {
        switch mode {
        case .newYear:
            return "元旦预览中"
        case .springFestival:
            return "春节预览中"
        case .christmas:
            return "圣诞预览中"
        case .off:
            return "节日已关"
        case .auto:
            switch activeFestival {
            case .newYear: return "元旦跨年"
            case .springFestival: return "新春贺岁"
            case .christmas: return "圣诞季"
            case .none: return "自动节日"
            }
        }
    }

    var badgeSymbol: String {
        switch mode {
        case .auto:
            return activeFestival == .none ? mode.symbol : activeFestival.symbol
        default:
            return mode.symbol
        }
    }

    var tooltipText: String {
        switch mode {
        case .auto:
            switch activeFestival {
            case .newYear:
                return "当前为元旦跨年氛围（12月28日–1月5日自动开启），点击可预览春节、圣诞或关闭"
            case .springFestival:
                return "当前为新春贺岁氛围（农历小年至元宵自动开启），点击可切换其他节日预览或关闭"
            case .christmas:
                return "当前为圣诞氛围（12月18日–27日自动开启），点击可预览元旦、春节或关闭"
            case .none:
                return "自动节日模式（自动随圣诞、元旦、春节换装），点击可提前预览各节日氛围"
            }
        case .newYear:
            return "正在预览元旦跨年氛围（小森林烟花彩旗、桌面小树金星丝带与大饼礼帽），点击切换春节预览"
        case .springFestival:
            return "正在预览春节贺岁氛围（春联灯笼、孔明灯烟花、福鼓互动与大饼福帽），点击切换圣诞预览"
        case .christmas:
            return "正在预览圣诞氛围（轻雪、雪人与圣诞树饰），点击切换关闭或恢复自动"
        case .off:
            return "已暂时关闭节日装饰，点击恢复自动节日模式"
        }
    }

    func cycleMode() {
        mode = mode.next
    }

    nonisolated static func resolveFestival(
        mode: XiaoyaSeasonalMode,
        date: Date = Date(),
        calendar: Calendar = .current
    ) -> (festival: XiaoyaActiveFestival, peak: Bool) {
        switch mode {
        case .christmas:
            return (.christmas, true)
        case .newYear:
            return (.newYear, true)
        case .springFestival:
            return (.springFestival, true)
        case .off:
            return (.none, false)
        case .auto:
            let comps = calendar.dateComponents([.month, .day], from: date)
            let month = comps.month ?? 0
            let day = comps.day ?? 0

            // 1. Christmas window (Dec 18 – Dec 27; peak Dec 24–25)
            if month == 12 && (18...27).contains(day) {
                return (.christmas, (24...25).contains(day))
            }

            // 2. New Year's Day window (Dec 28 – Jan 5; peak Dec 31–Jan 1)
            if (month == 12 && day >= 28) || (month == 1 && (1...5).contains(day)) {
                let peak = (month == 12 && day == 31) || (month == 1 && day == 1)
                return (.newYear, peak)
            }

            // 3. Spring Festival window using authentic Chinese lunar calendar
            //    (Lunar Dec 23 Little New Year through Lunar Jan 15 Lantern Festival; peak Eve–Day 7)
            var chineseCal = Calendar(identifier: .chinese)
            chineseCal.timeZone = calendar.timeZone
            let lunar = chineseCal.dateComponents([.month, .day, .isLeapMonth], from: date)
            let isLeap = lunar.isLeapMonth ?? false
            let lMonth = lunar.month ?? 0
            let lDay = lunar.day ?? 0
            if !isLeap {
                if lMonth == 12 && lDay >= 23 {
                    return (.springFestival, lDay >= 29)
                }
                if lMonth == 1 && (1...15).contains(lDay) {
                    return (.springFestival, (1...7).contains(lDay))
                }
            }
            return (.none, false)
        }
    }

    nonisolated static func resolveChristmasFlags(
        mode: XiaoyaSeasonalMode,
        date: Date = Date(),
        calendar: Calendar = .current
    ) -> (season: Bool, peak: Bool) {
        let resolved = resolveFestival(mode: mode, date: date, calendar: calendar)
        return (resolved.festival == .christmas, resolved.festival == .christmas && resolved.peak)
    }
}
