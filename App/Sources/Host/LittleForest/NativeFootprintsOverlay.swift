import AppKit
import SwiftUI

// MARK: - Standalone Floating Overlay: 成长足迹 (Shared Growth Ledger)

@MainActor
struct NativeFootprintsOverlay: View {
    @ObservedObject var store: LittleForestStore
    let accent: Color
    var onOpenLittleForest: (() -> Void)? = nil
    let onClose: () -> Void

    private let ink = Color(red: 0.078, green: 0.208, blue: 0.176)
    private let muted = Color(red: 0.357, green: 0.455, blue: 0.412)
    private let greenDeep = Color(red: 0.043, green: 0.431, blue: 0.310)

    var body: some View {
        ZStack {
            Color.black.opacity(0.24)
                .ignoresSafeArea()
                .onTapGesture {
                    onClose()
                }

            VStack(spacing: 12) {
                HStack(spacing: 12) {
                    HStack(spacing: 9) {
                        ZStack {
                            Circle()
                                .fill(Color(red: 0.996, green: 0.953, blue: 0.839))
                                .frame(width: 34, height: 34)
                            Image(systemName: "star.fill")
                                .font(.system(size: 15, weight: .bold))
                                .foregroundStyle(Color(red: 0.851, green: 0.467, blue: 0.024))
                        }

                        VStack(alignment: .leading, spacing: 1) {
                            Text("成长足迹")
                                .font(.system(size: 17.5, weight: .bold))
                                .foregroundStyle(ink)
                            Text(store.snapshot.streakDays > 0
                                 ? "已经连续打卡 \(store.snapshot.streakDays) 天啦 · 与小森林、桌面专注时钟实时共享"
                                 : "每天安静学习一点点 · 与小森林、桌面专注时钟实时共享")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(greenDeep.opacity(0.9))
                        }
                    }

                    Spacer(minLength: 10)

                    if let onOpenLittleForest {
                        Button(action: onOpenLittleForest) {
                            Label("去小森林", systemImage: "tree.fill")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(greenDeep)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(Color(red: 0.886, green: 0.961, blue: 0.918), in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }

                    Button(action: onClose) {
                        Image(systemName: "xmark")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(muted)
                            .frame(width: 32, height: 32)
                            .background(Color.white.opacity(0.60), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .help("关闭成长足迹")
                }

                footprintsContent
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .padding(18)
            .frame(maxWidth: 1040, maxHeight: 700)
            .xiaoyaLiquidGlass(in: RoundedRectangle(cornerRadius: 26, style: .continuous))
            .shadow(color: .black.opacity(0.22), radius: 26, y: 10)
            .padding(.horizontal, 24)
            .padding(.vertical, 24)
        }
    }

    private var footprintsContent: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 14) {
                // Top Band: Streak Hero + 7-Day Flower Sticker Book
                HStack(alignment: .top, spacing: 14) {
                    // Left Hero Card
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 12) {
                            ZStack {
                                Circle()
                                    .fill(Color(red: 0.996, green: 0.953, blue: 0.839))
                                    .frame(width: 48, height: 48)
                                Image(systemName: "star.fill")
                                    .font(.system(size: 22))
                                    .foregroundStyle(Color(red: 0.851, green: 0.467, blue: 0.024))
                            }
                            VStack(alignment: .leading, spacing: 2) {
                                Text(store.snapshot.streakDays > 0 ? "连续坚持 \(store.snapshot.streakDays) 天啦！" : "新的一周开始啦！")
                                    .font(.system(size: 16.5, weight: .bold))
                                    .foregroundStyle(ink)
                                Text(store.weekActiveDays > 0
                                     ? "每天安静学习一点点，小森林就会悄悄长大哦"
                                     : "完成今天的第一轮学习，点亮你的第一朵小花吧")
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(muted)
                            }
                        }

                        HStack(spacing: 8) {
                            miniMetricBox(value: "\(store.weekFocusMinutes) 分", label: "本周专注")
                            miniMetricBox(value: "\(store.weekActiveDays) / 7 天", label: "本周点亮")
                            miniMetricBox(value: "\(store.snapshot.totalEnergy) 颗", label: "累计能量")
                        }
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.white.opacity(0.62), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(Color.white.opacity(0.7), lineWidth: 1))

                    // Right 7-Day Sticker Book Card
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text("本周小花贴纸本")
                                .font(.system(size: 14.5, weight: .bold))
                                .foregroundStyle(ink)
                            Spacer()
                            Text("每完成一次学习，就能点亮一朵今日小花")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(muted)
                        }

                        let todayIdx = LittleForestSnapshot.currentWeekdayIndex()
                        HStack(spacing: 8) {
                            ForEach(store.snapshot.weekDays) { day in
                                let isDone = day.rounds > 0
                                let isToday = day.id == todayIdx
                                let isPast = day.id < todayIdx
                                VStack(spacing: 6) {
                                    Text(day.label)
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(isToday ? Color(red: 0.706, green: 0.325, blue: 0.035) : muted)

                                    flowerStickerIcon(isDone: isDone, isToday: isToday, isPast: isPast)
                                        .frame(width: 40, height: 40)

                                    Text(isDone ? "\(day.focusMinutes)分" : (isToday ? "今天加油" : (isPast ? "休息日" : "待点亮")))
                                        .font(.system(size: 10, weight: .semibold))
                                        .foregroundStyle(isDone ? greenDeep : muted)
                                        .lineLimit(1)
                                }
                                .padding(.vertical, 8)
                                .frame(maxWidth: .infinity)
                                .background(
                                    isDone
                                        ? Color(red: 0.886, green: 0.961, blue: 0.918).opacity(0.7)
                                        : (isToday ? Color(red: 0.996, green: 0.953, blue: 0.839).opacity(0.75) : Color.white.opacity(0.45)),
                                    in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                                )
                            }
                        }
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.white.opacity(0.62), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(Color.white.opacity(0.7), lineWidth: 1))
                }

                // Bottom Band: 8 Growth Milestones Wall
                let badges = buildMilestones()
                let litCount = badges.filter(\.unlocked).count
                HStack {
                    Text("我的成长勋章墙")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(ink)
                    Spacer()
                    Text("已点亮 \(litCount) / \(badges.count) 枚 · 与桌面专注时钟实时累计")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(muted)
                }

                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                    ForEach(badges) { badge in
                        milestoneCard(badge)
                    }
                }
            }
            .padding(.bottom, 6)
        }
    }

    private func miniMetricBox(value: String, label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value)
                .font(.system(size: 15.5, weight: .bold, design: .rounded))
                .foregroundStyle(ink)
            Text(label)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(muted)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(red: 0.94, green: 0.97, blue: 0.95), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func flowerStickerIcon(isDone: Bool, isToday: Bool, isPast: Bool) -> some View {
        Canvas { ctx, size in
            let c = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
            let r = min(size.width, size.height) * 0.45
            if isDone {
                ctx.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)), with: .color(Color(red: 0.882, green: 0.961, blue: 0.914)))
                for i in 0..<5 {
                    let a = Double(i) * 2 * .pi / 5 - .pi / 2
                    let px = c.x + CGFloat(cos(a)) * r * 0.42
                    let py = c.y + CGFloat(sin(a)) * r * 0.42
                    let pr = r * 0.25
                    ctx.fill(Path(ellipseIn: CGRect(x: px - pr, y: py - pr, width: pr * 2, height: pr * 2)), with: .color(Color(red: 0.204, green: 0.827, blue: 0.600)))
                }
                let cr = r * 0.24
                ctx.fill(Path(ellipseIn: CGRect(x: c.x - cr, y: c.y - cr, width: cr * 2, height: cr * 2)), with: .color(Color(red: 0.984, green: 0.749, blue: 0.141)))
            } else if isToday {
                ctx.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)), with: .color(Color(red: 0.996, green: 0.953, blue: 0.839)))
                var stem = Path()
                stem.move(to: CGPoint(x: c.x, y: c.y + r * 0.45))
                stem.addLine(to: CGPoint(x: c.x, y: c.y - r * 0.15))
                ctx.stroke(stem, with: .color(Color(red: 0.851, green: 0.467, blue: 0.024)), style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
                ctx.fill(Path(ellipseIn: CGRect(x: c.x - r * 0.36, y: c.y - r * 0.34, width: r * 0.34, height: r * 0.22)), with: .color(Color(red: 0.851, green: 0.467, blue: 0.024)))
                ctx.fill(Path(ellipseIn: CGRect(x: c.x + r * 0.02, y: c.y - r * 0.28, width: r * 0.34, height: r * 0.22)), with: .color(Color(red: 0.851, green: 0.467, blue: 0.024)))
            } else if isPast {
                ctx.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)), with: .color(Color(red: 0.086, green: 0.22, blue: 0.188).opacity(0.06)))
                var arc = Path()
                arc.addArc(center: CGPoint(x: c.x, y: c.y + 2), radius: r * 0.36, startAngle: .radians(.pi), endAngle: .radians(0), clockwise: false)
                ctx.stroke(arc, with: .color(Color(red: 0.608, green: 0.690, blue: 0.647)), style: StrokeStyle(lineWidth: 2, lineCap: .round))
            } else {
                let circle = Path(ellipseIn: CGRect(x: c.x - r * 0.86, y: c.y - r * 0.86, width: r * 1.72, height: r * 1.72))
                ctx.stroke(circle, with: .color(Color(red: 0.086, green: 0.22, blue: 0.188).opacity(0.18)), style: StrokeStyle(lineWidth: 1.6, dash: [4, 3]))
            }
        }
    }

    private struct ForestMilestone: Identifiable {
        let id: String
        let symbol: String
        let title: String
        let desc: String
        let bgHex: String
        let fgHex: String
        let unlocked: Bool
        let cur: Int
        let target: Int
        let unit: String
    }

    private func buildMilestones() -> [ForestMilestone] {
        let s = store.snapshot
        let picked = store.totalPickedFruits
        let species = store.unlockedSpeciesCount
        let activeDays = store.weekActiveDays
        return [
            ForestMilestone(id: "sprout", symbol: "leaf.fill", title: "初露新芽", desc: "完成第 1 次安静专注", bgHex: "#DFF4E8", fgHex: "#0B875B", unlocked: s.totalSessions >= 1 || s.totalEnergy >= 1, cur: min(1, s.totalSessions), target: 1, unit: "次"),
            ForestMilestone(id: "streak3", symbol: "star.fill", title: "连学 3 天小达人", desc: "连续 3 天给小树浇能量", bgHex: "#FEF3D6", fgHex: "#D97706", unlocked: s.streakDays >= 3, cur: min(3, s.streakDays), target: 3, unit: "天"),
            ForestMilestone(id: "fruit1", symbol: "apple.logo", title: "第一颗熟果", desc: "亲手摘下树上的成熟果子", bgHex: "#FDE8E8", fgHex: "#E05246", unlocked: picked >= 1, cur: min(1, picked), target: 1, unit: "颗"),
            ForestMilestone(id: "forest2", symbol: "tree.fill", title: "小森林园丁", desc: "种出 2 种不同的果树", bgHex: "#E0F2FE", fgHex: "#0284C7", unlocked: species >= 2, cur: min(2, species), target: 2, unit: "种"),
            ForestMilestone(id: "study", symbol: "book.fill", title: "字词小能手", desc: "完成英语跟读或语文听写", bgHex: "#EDE9FE", fgHex: "#7C3AED", unlocked: s.hasStudyActivity, cur: s.hasStudyActivity ? 1 : 0, target: 1, unit: "次"),
            ForestMilestone(id: "sun7", symbol: "sun.max.fill", title: "一周满花奖", desc: "单周点亮 7 朵成长小花", bgHex: "#FEF3C7", fgHex: "#D97706", unlocked: activeDays >= 7, cur: min(7, activeDays), target: 7, unit: "天"),
            ForestMilestone(id: "basket10", symbol: "basket.fill", title: "果篮满满", desc: "累计亲手采摘 10 颗果子", bgHex: "#FEE2E2", fgHex: "#DC2626", unlocked: picked >= 10, cur: min(10, picked), target: 10, unit: "颗"),
            ForestMilestone(id: "focus300", symbol: "bolt.fill", title: "专注小达人", desc: "累计安静专注达到 300 分钟", bgHex: "#DCFCE7", fgHex: "#15803D", unlocked: s.totalFocusMinutes >= 300, cur: min(300, s.totalFocusMinutes), target: 300, unit: "分"),
        ]
    }

    private func milestoneCard(_ ms: ForestMilestone) -> some View {
        let fg = ms.unlocked ? (Color(xiaoyaHex: ms.fgHex) ?? greenDeep) : Color(red: 0.557, green: 0.639, blue: 0.596)
        let bg = ms.unlocked ? (Color(xiaoyaHex: ms.bgHex) ?? Color.green.opacity(0.15)) : Color.primary.opacity(0.06)
        let frac = min(1.0, max(0.06, Double(ms.cur) / Double(max(1, ms.target))))

        return HStack(alignment: .top, spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(bg)
                    .frame(width: 40, height: 40)
                Image(systemName: ms.symbol)
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(fg)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(ms.title)
                    .font(.system(size: 12.5, weight: .bold))
                    .foregroundStyle(ms.unlocked ? ink : muted)
                    .lineLimit(1)
                Text(ms.desc)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(muted)
                    .lineLimit(2)

                if ms.unlocked {
                    Text("已点亮")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(greenDeep)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Color(red: 0.886, green: 0.961, blue: 0.918), in: Capsule())
                        .padding(.top, 2)
                } else {
                    HStack(spacing: 6) {
                        GeometryReader { g in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color.primary.opacity(0.08))
                                Capsule().fill(greenDeep.opacity(0.7)).frame(width: g.size.width * frac)
                            }
                        }
                        .frame(height: 5)
                        Text("\(ms.cur)/\(ms.target)\(ms.unit)")
                            .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(muted)
                    }
                    .padding(.top, 3)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(11)
        .background(Color.white.opacity(ms.unlocked ? 0.68 : 0.42), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Color.white.opacity(0.65), lineWidth: 1))
    }

}
