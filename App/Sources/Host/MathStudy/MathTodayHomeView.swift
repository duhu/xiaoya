import SwiftUI
import XiaoyaCore
import XiaoyaUI

@MainActor
struct MathTodayHomeView: View {
    @ObservedObject var controller: MathStudyController
    let accent: Color

    private var contrast: XiaoyaAccentContrast { XiaoyaAccentContrast(accent) }

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 20) {
                headerBanner

                if let error = controller.errorMessage {
                    errorBanner(error)
                }

                if let dispatched = controller.today?.pendingWeakPacks, !dispatched.isEmpty {
                    parentDispatchedSection(dispatched)
                }

                missionsSection

                if let topWP = controller.today?.topWeakPoints, !topWP.isEmpty {
                    weakPointsHighlightSection(topWP)
                }

                monstersSection

                if let recent = controller.today?.recentSessions, !recent.isEmpty {
                    recentSessionsSection(recent)
                }
            }
            .padding(.bottom, 24)
        }
    }

    private var headerBanner: some View {
        let summary = controller.today?.summary
        let cards = controller.today?.cards
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 14) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("今天把计算拆开算，一步都不漏")
                        .font(XiaoyaType.rounded(XiaoyaType.pageTitle, weight: .bold))
                        .foregroundStyle(XiaoyaPalette.ink)
                    Text("百以内加减地基 + 三上笔算收口 + 三下两位数乘两位数预习")
                        .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .medium))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                }

                Spacer(minLength: 12)

                HStack(spacing: 10) {
                    metricChip(
                        title: "今日完成",
                        value: "\(summary?.todayQuestionsDone ?? 0) 题",
                        symbol: "checkmark.circle",
                        tint: accent
                    )
                    metricChip(
                        title: "待灭怪兽",
                        value: "\(summary?.activeMonstersCount ?? 0) 只",
                        symbol: "ant",
                        tint: (summary?.activeMonstersCount ?? 0) > 0 ? XiaoyaPalette.statusAmber : accent
                    )
                    metricChip(
                        title: "综合掌握",
                        value: "\(summary?.overallMastery ?? 0)%",
                        symbol: "chart.line.uptrend.xyaxis",
                        tint: accent
                    )
                }
            }

            if let cards {
                Divider().overlay(XiaoyaPalette.hairline)
                HStack(spacing: 14) {
                    cardStatusPill(
                        symbol: "bolt.fill",
                        title: "口算 · \(cards.oralCard.name)",
                        detail: cards.oralCheckedToday
                            ? "今日已打卡（\(cards.oralCard.points ?? 0)/\(cards.oralCard.goal ?? 3) 格）"
                            : "完成 1 轮即打卡（\(cards.oralCard.points ?? 0)/\(cards.oralCard.goal ?? 3) 格）",
                        active: cards.oralCheckedToday,
                        tint: accent
                    )
                    cardStatusPill(
                        symbol: "flame.fill",
                        title: "口算达人 · \(cards.speedCard.name)",
                        detail: "20 题 8 分钟全对自动发卡（已获 \(cards.speedCard.earned) 张）",
                        active: cards.speedCard.earned > 0,
                        tint: XiaoyaPalette.statusAmber
                    )
                    cardStatusPill(
                        symbol: "shield.lefthalf.filled",
                        title: "订正 · \(cards.fixCard.name)",
                        detail: "击退错点怪兽打卡（\(cards.fixCard.points ?? 0)/\(cards.fixCard.goal ?? 3) 格）",
                        active: (cards.fixCard.points ?? 0) > 0,
                        tint: accent
                    )
                }
            }
        }
        .xiaoyaPaperCard(cornerRadius: 20, padding: 20)
    }

    private func parentDispatchedSection(_ packs: [MathPendingWeakPack]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "envelope.badge.fill")
                    .font(XiaoyaType.rounded(16, weight: .bold))
                    .foregroundStyle(contrast.onPaper)
                Text("家长派发的薄弱点定制专题")
                    .font(XiaoyaType.rounded(XiaoyaType.cardTitle, weight: .bold))
                    .foregroundStyle(XiaoyaPalette.ink)
                Text("共 \(packs.count) 份待完成")
                    .font(XiaoyaType.rounded(XiaoyaType.floor, weight: .semibold))
                    .foregroundStyle(contrast.onPaper)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 3)
                    .background(accent.opacity(0.12), in: Capsule())
                Spacer()
            }

            VStack(spacing: 8) {
                ForEach(packs) { pack in
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(pack.targetName)
                                .font(XiaoyaType.rounded(XiaoyaType.body, weight: .bold))
                                .foregroundStyle(XiaoyaPalette.ink)
                            Text("3 关定向巩固 · 共 \(pack.totalCount) 题 · 派发日期 \(pack.day)（完成后自动打勾对应数学作业）")
                                .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .medium))
                                .foregroundStyle(XiaoyaPalette.secondaryInk)
                        }
                        Spacer()
                        Button {
                            controller.openPendingWeakPack(packId: pack.packId)
                        } label: {
                            Label("马上开始过关", systemImage: "play.fill")
                        }
                        .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent, compact: true))
                        .disabled(controller.isCreatingWeakPack)
                    }
                    .padding(12)
                    .background(Color.white, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(accent.opacity(0.24), lineWidth: 1)
                    )
                }
            }
        }
        .xiaoyaPaperCard(cornerRadius: 18, padding: 16, borderColor: accent.opacity(0.35))
    }

    private var missionsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("今日推荐任务")
                .font(XiaoyaType.rounded(XiaoyaType.sectionTitle, weight: .bold))
                .foregroundStyle(XiaoyaPalette.ink)

            HStack(alignment: .top, spacing: 14) {
                missionCard(
                    badge: "5 分钟必做",
                    title: "今日过程拆解热身",
                    subtitle: "智能混排 6 题：优先复诊小怪兽错点 + 基础拆解 + 1 题小医生找茬",
                    symbol: "puzzlepiece.extension",
                    buttonTitle: "开始热身",
                    emphasized: true
                ) {
                    controller.startSession(mode: .todayWarmup, count: 6)
                }

                missionCard(
                    badge: (controller.today?.pendingPaperBatches?.isEmpty == false)
                        ? "有 \(controller.today?.pendingPaperBatches?.count ?? 0) 份待批改"
                        : "纸笔双轨 · 桌拍秒批",
                    title: "今日靶向纸质计算单",
                    subtitle: "按 40% 小怪兽错点混排 A4 计算单，打印计时手写后桌拍批改，错题自动回流拆解营",
                    symbol: "printer.filled.and.paper",
                    buttonTitle: "进入纸笔计算单",
                    emphasized: false
                ) {
                    controller.screen = .paper
                }

                missionCard(
                    badge: "冲刺疾风算隼卡",
                    title: "8 分钟口算达人冲刺",
                    subtitle: "20 题 L3 无脚手架独立算，8 分钟内 100% 全对自动颁发口算达人卡",
                    symbol: "timer",
                    buttonTitle: "开始计时冲刺",
                    emphasized: false
                ) {
                    controller.startSession(mode: .timedSprint, count: 20, scaffoldLevel: 3)
                }
            }
        }
    }

    private func weakPointsHighlightSection(_ points: [MathWeakPointSummary]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Text("高频薄弱点 · 靶向定制突破")
                    .font(XiaoyaType.rounded(XiaoyaType.sectionTitle, weight: .bold))
                    .foregroundStyle(XiaoyaPalette.ink)
                Spacer()
                Button {
                    controller.openWeakPointsPicker()
                } label: {
                    Label("选择薄弱点定制练习", systemImage: "target")
                }
                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, emphasized: true, compact: true))
            }

            HStack(alignment: .top, spacing: 12) {
                ForEach(points.prefix(3)) { wp in
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 8) {
                            Text(wp.name)
                                .font(XiaoyaType.rounded(XiaoyaType.body, weight: .bold))
                                .foregroundStyle(XiaoyaPalette.ink)
                                .lineLimit(1)
                            Spacer()
                            Text("出错 \(wp.totalWrongCount) 次")
                                .font(XiaoyaType.rounded(XiaoyaType.floor, weight: .bold))
                                .foregroundStyle(XiaoyaPalette.statusCoral)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(XiaoyaPalette.statusCoral.opacity(0.10), in: Capsule())
                        }

                        Text(
                            wp.availableBankCount > 0
                                ? "原错题重算 + \(wp.availableBankCount) 道同考点题库新题 + 变式验真"
                                : "原错题重算 + 过程拆解 / Python 验算变式"
                        )
                        .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .regular))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                        .lineLimit(2)

                        HStack(spacing: 8) {
                            Button("去练习") {
                                controller.startWeakPointPack(dimension: "kp", targetKey: wp.id, delivery: "screen", count: 6)
                            }
                            .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent, compact: true))
                            .disabled(controller.isCreatingWeakPack)

                            if wp.supportsPaperCalcDrill {
                                Button("打 A4 单") {
                                    controller.startWeakPointPack(dimension: "kp", targetKey: wp.id, delivery: "paper", count: 12)
                                }
                                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                                .disabled(controller.isCreatingWeakPack)
                            }
                            Spacer()
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                    .xiaoyaPaperCard(cornerRadius: 16, padding: 14, borderColor: accent.opacity(0.24))
                }
            }
        }
    }

    private var monstersSection: some View {
        let active = controller.today?.activeMonsters ?? []
        let defeatedCount = controller.today?.defeatedMonsters.count ?? 0

        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Text("我的小怪兽病历本")
                    .font(XiaoyaType.rounded(XiaoyaType.sectionTitle, weight: .bold))
                    .foregroundStyle(XiaoyaPalette.ink)

                if defeatedCount > 0 {
                    Text("已封印 \(defeatedCount) 只")
                        .font(XiaoyaType.rounded(XiaoyaType.floor, weight: .semibold))
                        .foregroundStyle(contrast.onPaper)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(accent.opacity(0.12), in: Capsule())
                }

                Spacer()

                Button {
                    controller.startSession(mode: .doctorCheck, count: 5)
                } label: {
                    Label("算式小医生找茬", systemImage: "stethoscope")
                }
                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))

                if !active.isEmpty {
                    Button {
                        controller.startSession(mode: .monsterHunt, count: 6)
                    } label: {
                        Label("一键围剿全部", systemImage: "scope")
                    }
                    .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent, compact: true))
                }
            }

            if active.isEmpty {
                HStack(spacing: 14) {
                    Image(systemName: "checkmark.shield.fill")
                        .font(XiaoyaType.rounded(26, weight: .semibold))
                        .foregroundStyle(contrast.onPaper)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("太干净了！目前没有反复出错的小怪兽")
                            .font(XiaoyaType.rounded(XiaoyaType.body, weight: .semibold))
                            .foregroundStyle(XiaoyaPalette.ink)
                        Text("开始一轮「今日过程拆解热身」或「算式小医生找茬」，小芽会自动追踪容易漏进位、忘借位、漏 0 的细节。")
                            .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .regular))
                            .foregroundStyle(XiaoyaPalette.secondaryInk)
                    }
                    Spacer()
                }
                .xiaoyaPaperCard(cornerRadius: 18, padding: 18)
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 290), spacing: 12)], spacing: 12) {
                    ForEach(active) { monster in
                        monsterCard(monster)
                    }
                }
            }
        }
    }

    private func monsterCard(_ monster: MathErrorMonster) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 8) {
                Image(systemName: "ant.fill")
                    .font(XiaoyaType.rounded(15, weight: .semibold))
                    .foregroundStyle(XiaoyaPalette.statusCoral)
                Text(monster.monsterName)
                    .font(XiaoyaType.rounded(XiaoyaType.body, weight: .bold))
                    .foregroundStyle(XiaoyaPalette.ink)
                Spacer()
                Text("出错 \(monster.hitCount) 次")
                    .font(XiaoyaType.rounded(XiaoyaType.floor, weight: .semibold))
                    .foregroundStyle(XiaoyaPalette.statusCoral)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(XiaoyaPalette.statusCoral.opacity(0.10), in: Capsule())
            }

            Text("\(monster.skillTitle) · 示例 \(monster.sampleExpression)")
                .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                .foregroundStyle(XiaoyaPalette.secondaryInk)

            Text(monster.prescription)
                .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .regular))
                .foregroundStyle(XiaoyaPalette.ink)
                .lineLimit(2)

            HStack(spacing: 8) {
                HStack(spacing: 5) {
                    ForEach(0 ..< max(1, monster.streakGoal), id: \.self) { idx in
                        Circle()
                            .fill(idx < monster.streakClean ? accent : XiaoyaPalette.strongHairline)
                            .frame(width: 9, height: 9)
                    }
                }
                Text("跨天稳过 \(monster.streakClean)/\(monster.streakGoal)")
                    .font(XiaoyaType.rounded(XiaoyaType.floor, weight: .medium))
                    .foregroundStyle(XiaoyaPalette.secondaryInk)
                Spacer()
                Button("马上捉拿") {
                    controller.startSession(mode: .monsterHunt, count: 5, monsterId: monster.id)
                }
                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, emphasized: true, compact: true))
            }
        }
        .xiaoyaPaperCard(
            cornerRadius: 16,
            padding: 16,
            borderColor: XiaoyaPalette.statusAmber.opacity(0.28)
        )
    }

    private func recentSessionsSection(_ sessions: [MathRecentSession]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("最近练习足迹")
                .font(XiaoyaType.rounded(XiaoyaType.sectionTitle, weight: .bold))
                .foregroundStyle(XiaoyaPalette.ink)

            VStack(spacing: 8) {
                ForEach(sessions.prefix(5)) { session in
                    let modeTitle = MathPracticeMode(rawValue: session.mode)?.displayTitle ?? session.mode
                    HStack(spacing: 12) {
                        Text(session.day)
                            .font(XiaoyaType.mono(XiaoyaType.caption, weight: .semibold))
                            .foregroundStyle(XiaoyaPalette.secondaryInk)
                        Text(modeTitle)
                            .font(XiaoyaType.rounded(XiaoyaType.body, weight: .semibold))
                            .foregroundStyle(XiaoyaPalette.ink)
                        Spacer()
                        Text("\(session.correctCount)/\(session.totalCount) 题")
                            .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .semibold))
                            .foregroundStyle(session.correctCount == session.totalCount ? contrast.onPaper : XiaoyaPalette.ink)
                        Text(MathScaffoldHelpers.formatClock(seconds: session.durationMs / 1000))
                            .font(XiaoyaType.mono(XiaoyaType.caption, weight: .medium))
                            .foregroundStyle(XiaoyaPalette.secondaryInk)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(XiaoyaPalette.subtleSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            }
            .xiaoyaPaperCard(cornerRadius: 18, padding: 16)
        }
    }

    private func missionCard(
        badge: String,
        title: String,
        subtitle: String,
        symbol: String,
        buttonTitle: String,
        emphasized: Bool,
        action: @escaping () -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(badge)
                    .font(XiaoyaType.rounded(XiaoyaType.floor, weight: .semibold))
                    .foregroundStyle(emphasized ? contrast.onPaper : XiaoyaPalette.secondaryInk)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background((emphasized ? accent : XiaoyaPalette.ink).opacity(0.09), in: Capsule())
                Spacer()
                Image(systemName: symbol)
                    .font(XiaoyaType.rounded(18, weight: .semibold))
                    .foregroundStyle(contrast.onPaper)
            }

            Text(title)
                .font(XiaoyaType.rounded(XiaoyaType.cardTitle, weight: .bold))
                .foregroundStyle(XiaoyaPalette.ink)

            Text(subtitle)
                .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .regular))
                .foregroundStyle(XiaoyaPalette.secondaryInk)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 4)

            if emphasized {
                Button(action: action) {
                    HStack {
                        Text(buttonTitle)
                        Spacer()
                        Image(systemName: "arrow.right")
                    }
                }
                .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent))
            } else {
                Button(action: action) {
                    HStack {
                        Text(buttonTitle)
                        Spacer()
                        Image(systemName: "arrow.right")
                    }
                }
                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, emphasized: true))
            }
        }
        .frame(maxWidth: .infinity, minHeight: 205, alignment: .topLeading)
        .xiaoyaPaperCard(
            cornerRadius: 18,
            padding: 18,
            borderColor: emphasized ? accent.opacity(0.32) : nil
        )
    }

    private func metricChip(title: String, value: String, symbol: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 5) {
                Image(systemName: symbol)
                    .font(XiaoyaType.rounded(13, weight: .semibold))
                    .foregroundStyle(tint)
                Text(title)
                    .font(XiaoyaType.rounded(XiaoyaType.floor, weight: .medium))
                    .foregroundStyle(XiaoyaPalette.secondaryInk)
            }
            Text(value)
                .font(XiaoyaType.rounded(XiaoyaType.cardTitle, weight: .bold))
                .foregroundStyle(XiaoyaPalette.ink)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(XiaoyaPalette.subtleSurface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func cardStatusPill(symbol: String, title: String, detail: String, active: Bool, tint: Color) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol)
                .font(XiaoyaType.rounded(14, weight: .semibold))
                .foregroundStyle(active ? tint : XiaoyaPalette.tertiaryInk)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .bold))
                    .foregroundStyle(XiaoyaPalette.ink)
                Text(detail)
                    .font(XiaoyaType.rounded(XiaoyaType.floor, weight: .regular))
                    .foregroundStyle(XiaoyaPalette.secondaryInk)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func errorBanner(_ message: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(XiaoyaPalette.statusCoral)
            Text(message)
                .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .medium))
                .foregroundStyle(XiaoyaPalette.ink)
            Spacer()
            Button("重试") {
                controller.refreshToday()
            }
            .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
        }
        .xiaoyaPaperCard(cornerRadius: 14, padding: 14, borderColor: XiaoyaPalette.statusCoral.opacity(0.35))
    }
}
