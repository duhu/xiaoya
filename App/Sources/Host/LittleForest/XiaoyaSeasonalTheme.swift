import Foundation
import SwiftUI

/// Seasonal atmosphere mode shared across Little Forest, desktop potted tree, and Dabing pet.
/// - `auto`: Automatically enables Christmas atmosphere from Dec 18 through Dec 27 (peak on Dec 24–25),
///   then seamlessly returns to normal morning-paper scenery on Dec 28 without needing a release.
/// - `christmas`: Forces Christmas atmosphere on so parents/kids can preview it ahead of time.
/// - `off`: Forces everyday scenery on.
enum XiaoyaSeasonalMode: String, CaseIterable, Identifiable, Sendable {
    case auto
    case christmas
    case off

    var id: String { rawValue }

    var shortLabel: String {
        switch self {
        case .auto: return "自动节日"
        case .christmas: return "圣诞预览"
        case .off: return "平时画面"
        }
    }

    var symbol: String {
        switch self {
        case .auto: return "sparkles"
        case .christmas: return "snowflake"
        case .off: return "sun.max"
        }
    }

    var next: XiaoyaSeasonalMode {
        switch self {
        case .auto: return .christmas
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

    /// True during Christmas week (Dec 18 – Dec 27) or when preview mode is explicitly enabled.
    var isChristmasSeason: Bool {
        Self.resolveChristmasFlags(mode: mode, date: Date()).season
    }

    /// True on Christmas Eve / Christmas Day (Dec 24 – Dec 25) or when preview mode is explicitly enabled.
    var isChristmasPeak: Bool {
        Self.resolveChristmasFlags(mode: mode, date: Date()).peak
    }

    var badgeLabel: String {
        switch mode {
        case .christmas:
            return "圣诞预览中"
        case .off:
            return "圣诞已关"
        case .auto:
            return isChristmasSeason ? "圣诞季" : "自动节日"
        }
    }

    var tooltipText: String {
        switch mode {
        case .auto:
            return isChristmasSeason
                ? "当前为圣诞氛围（12月18日–27日自动开启），点击可切换预览或关闭"
                : "自动节日模式（12月18日–27日自动开启圣诞氛围），点击可提前预览圣诞效果"
        case .christmas:
            return "正在提前预览圣诞氛围（小森林、桌面小树与大饼已换装），点击可切换关闭或恢复自动"
        case .off:
            return "已暂时关闭节日装饰，点击恢复自动节日模式"
        }
    }

    func cycleMode() {
        mode = mode.next
    }

    nonisolated static func resolveChristmasFlags(
        mode: XiaoyaSeasonalMode,
        date: Date = Date(),
        calendar: Calendar = .current
    ) -> (season: Bool, peak: Bool) {
        switch mode {
        case .christmas:
            return (true, true)
        case .off:
            return (false, false)
        case .auto:
            let comps = calendar.dateComponents([.month, .day], from: date)
            guard comps.month == 12, let day = comps.day else {
                return (false, false)
            }
            let season = (18...27).contains(day)
            let peak = (24...25).contains(day)
            return (season, peak)
        }
    }
}
