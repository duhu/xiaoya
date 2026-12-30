import SwiftUI
import XiaoyaCore
import XiaoyaUI

@MainActor
struct MathSessionReportView: View {
    @ObservedObject var controller: MathStudyController
    let report: MathSessionSubmitResponse
    let accent: Color

    private var contrast: XiaoyaAccentContrast { XiaoyaAccentContrast(accent) }
    private var accuracyPercent: Int { Int(round(report.accuracy * 100)) }

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 18) {
                summaryHeroCard

                if !report.cardsAwarded.isEmpty {
                    cardsAwardedBanner
                }

                if let completedHW = report.completedHomeworkTitles, !completedHW.isEmpty {
                    HStack(spacing: 10) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(XiaoyaType.rounded(20, weight: .bold))
                            .foregroundStyle(contrast.onPaper)
                        Text("已自动联动打卡今日数学作业：\(completedHW.joined(separator: "、"))")
                            .font(XiaoyaType.rounded(XiaoyaType.body, weight: .semibold))
                            .foregroundStyle(XiaoyaPalette.ink)
                        Spacer()
                    }
                    .xiaoyaPaperCard(cornerRadius: 16, padding: 14, borderColor: accent.opacity(0.32))
                }

                if !report.defeatedMonsters.isEmpty || !report.capturedMonsters.isEmpty {
                    monstersDeltaSection
                }

                itemsDiagnosticSection

                HStack(spacing: 12) {
                    if report.correctCount < report.totalCount {
                        Button {
                            controller.startPaperWrongReview(sourceSessionId: report.sessionId)
                        } label: {
                            Label("把错题带回过程拆解营重练", systemImage: "puzzlepiece.extension")
                        }
                        .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent))
                    }

                    Button {
                        controller.retrySameMode()
                    } label: {
                        Label(report.deliveryKind == "paper" ? "再出一份计算单" : "再来一轮", systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(
                        report.correctCount < report.totalCount
                            ? AnyReportButtonStyle(XiaoyaSecondaryButtonStyle(accent: accent, emphasized: true))
                            : AnyReportButtonStyle(XiaoyaPrimaryButtonStyle(accent: accent))
                    )

                    Button {
                        controller.exitPractice()
                    } label: {
                        Label("返回小芽数学", systemImage: "house")
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent))
                    Spacer()
                }
            }
            .frame(maxWidth: 920)
            .frame(maxWidth: .infinity)
            .padding(.bottom, 24)
        }
    }

    private var summaryHeroCard: some View {
        HStack(spacing: 20) {
            VStack(alignment: .leading, spacing: 6) {
                Text(report.correctCount == report.totalCount ? "全对通关！计算过程稳稳的" : "本轮完成！来看看抓到了哪些小细节")
                    .font(XiaoyaType.rounded(XiaoyaType.pageTitle, weight: .bold))
                    .foregroundStyle(XiaoyaPalette.ink)
                Text("答对 \(report.correctCount) / \(report.totalCount) 题 · 用时 \(MathScaffoldHelpers.formatClock(seconds: report.durationMs / 1000))")
                    .font(XiaoyaType.rounded(XiaoyaType.body, weight: .semibold))
                    .foregroundStyle(XiaoyaPalette.secondaryInk)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text("\(accuracyPercent)%")
                    .font(XiaoyaType.rounded(38, weight: .bold))
                    .foregroundStyle(report.correctCount == report.totalCount ? contrast.onPaper : XiaoyaPalette.statusAmber)
                Text("本轮正确率")
                    .font(XiaoyaType.rounded(XiaoyaType.floor, weight: .semibold))
                    .foregroundStyle(XiaoyaPalette.secondaryInk)
            }
        }
        .xiaoyaPaperCard(cornerRadius: 20, padding: 22, borderColor: accent.opacity(0.32))
    }

    private var cardsAwardedBanner: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("守护兽卡奖励", systemImage: "sparkles")
                .font(XiaoyaType.rounded(XiaoyaType.sectionTitle, weight: .bold))
                .foregroundStyle(contrast.onPaper)

            ForEach(report.cardsAwarded) { card in
                HStack(spacing: 10) {
                    Image(systemName: card.kind == "card_issued" ? "star.circle.fill" : "checkmark.seal.fill")
                        .font(XiaoyaType.rounded(20, weight: .bold))
                        .foregroundStyle(card.kind == "card_issued" ? XiaoyaPalette.statusAmber : contrast.onPaper)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(card.subject) · \(card.name)")
                            .font(XiaoyaType.rounded(XiaoyaType.body, weight: .bold))
                            .foregroundStyle(XiaoyaPalette.ink)
                        Text(card.reason)
                            .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .medium))
                            .foregroundStyle(XiaoyaPalette.secondaryInk)
                    }
                    Spacer()
                }
                .padding(12)
                .background(accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        }
        .xiaoyaPaperCard(cornerRadius: 18, padding: 18)
    }

    private var monstersDeltaSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !report.defeatedMonsters.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Label("成功封印小怪兽", systemImage: "shield.checkered")
                        .font(XiaoyaType.rounded(XiaoyaType.sectionTitle, weight: .bold))
                        .foregroundStyle(contrast.onPaper)
                    ForEach(report.defeatedMonsters) { m in
                        Text("\(m.monsterName)（\(m.skillTitle)）已连续跨天稳过，正式收入图鉴！")
                            .font(XiaoyaType.rounded(XiaoyaType.body, weight: .semibold))
                            .foregroundStyle(XiaoyaPalette.ink)
                    }
                }
                .xiaoyaPaperCard(cornerRadius: 16, padding: 16, borderColor: accent.opacity(0.35))
            }

            if !report.capturedMonsters.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Label("本轮发现的错因小怪兽（已加入病历本自动巩固）", systemImage: "ant.fill")
                        .font(XiaoyaType.rounded(XiaoyaType.sectionTitle, weight: .bold))
                        .foregroundStyle(XiaoyaPalette.statusAmber)
                    ForEach(report.capturedMonsters) { m in
                        HStack(alignment: .top, spacing: 10) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("\(m.monsterName) · \(m.skillTitle)")
                                    .font(XiaoyaType.rounded(XiaoyaType.body, weight: .bold))
                                    .foregroundStyle(XiaoyaPalette.ink)
                                Text("处方：\(m.prescription)")
                                    .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .regular))
                                    .foregroundStyle(XiaoyaPalette.secondaryInk)
                            }
                            Spacer()
                            Button("马上复诊") {
                                controller.startSession(mode: .monsterHunt, count: 5, monsterId: m.id)
                            }
                            .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, emphasized: true, compact: true))
                        }
                        .padding(12)
                        .background(XiaoyaPalette.statusAmber.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                }
                .xiaoyaPaperCard(cornerRadius: 16, padding: 16)
            }
        }
    }

    private var itemsDiagnosticSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("逐题核对与算理诊断")
                .font(XiaoyaType.rounded(XiaoyaType.sectionTitle, weight: .bold))
                .foregroundStyle(XiaoyaPalette.ink)

            VStack(spacing: 8) {
                ForEach(report.items) { diag in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 12) {
                            Image(systemName: diag.isCorrect ? "checkmark.circle.fill" : "xmark.circle.fill")
                                .font(XiaoyaType.rounded(18, weight: .semibold))
                                .foregroundStyle(diag.isCorrect ? contrast.onPaper : XiaoyaPalette.statusCoral)

                            Text("\(diag.index + 1). \(diag.expression) = \(diag.expectedAnswer)")
                                .font(XiaoyaType.mono(18, weight: .bold))
                                .foregroundStyle(XiaoyaPalette.ink)

                            Spacer()

                            if !diag.isCorrect {
                                Text("我填了：\(diag.childAnswer.isEmpty ? "空" : diag.childAnswer)")
                                    .font(XiaoyaType.mono(XiaoyaType.subhead, weight: .semibold))
                                    .foregroundStyle(XiaoyaPalette.statusCoral)
                            }

                            if let monster = diag.monsterName {
                                Text(monster)
                                    .font(XiaoyaType.rounded(XiaoyaType.floor, weight: .semibold))
                                    .foregroundStyle(XiaoyaPalette.statusAmber)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(XiaoyaPalette.statusAmber.opacity(0.12), in: Capsule())
                            }
                        }

                        if let expl = diag.explanation, !expl.isEmpty {
                            Text(expl)
                                .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .regular))
                                .foregroundStyle(XiaoyaPalette.secondaryInk)
                                .padding(.leading, 30)
                        }
                    }
                    .padding(12)
                    .background(XiaoyaPalette.subtleSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            }
            .xiaoyaPaperCard(cornerRadius: 18, padding: 16)
        }
    }
}

private struct AnyReportButtonStyle: ButtonStyle {
    private let builder: (Configuration) -> AnyView

    init<S: ButtonStyle>(_ style: S) {
        builder = { config in AnyView(style.makeBody(configuration: config)) }
    }

    func makeBody(configuration: Configuration) -> some View {
        builder(configuration)
    }
}
