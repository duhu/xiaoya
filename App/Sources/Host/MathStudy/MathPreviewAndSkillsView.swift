import SwiftUI
import XiaoyaCore
import XiaoyaUI

@MainActor
struct MathPreviewAndSkillsView: View {
    @ObservedObject var controller: MathStudyController
    let isPreviewFocus: Bool
    let accent: Color

    private var contrast: XiaoyaAccentContrast { XiaoyaAccentContrast(accent) }

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 20) {
                if isPreviewFocus {
                    previewHeroCard
                } else {
                    campQuickBar
                }

                let tracks: [MathStudyTrack] = isPreviewFocus
                    ? [.g3s2Preview, .g3s1, .foundation]
                    : [.foundation, .g3s1, .g3s2Preview]

                ForEach(tracks) { track in
                    let items = (controller.today?.skills ?? []).filter { $0.track == track.rawValue }
                    if !items.isEmpty {
                        trackSection(track: track, skills: items)
                    }
                }
            }
            .padding(.bottom, 24)
        }
    }

    private var campQuickBar: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 5) {
                Text("过程拆解营 · 扶着走 → 半扶走 → 独立算")
                    .font(XiaoyaType.rounded(XiaoyaType.cardTitle, weight: .bold))
                    .foregroundStyle(XiaoyaPalette.ink)
                Text("每项技能自动记住当前脚手架等级，连续稳过自动撤掉提示框；也可以直接切换 L1/L2/L3 体验。")
                    .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .regular))
                    .foregroundStyle(XiaoyaPalette.secondaryInk)
            }
            Spacer()
            Button {
                controller.startSession(mode: .doctorCheck, count: 5)
            } label: {
                Label("小医生找茬", systemImage: "stethoscope")
            }
            .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, emphasized: true))

            Button {
                controller.startSession(mode: .timedSprint, count: 20, scaffoldLevel: 3)
            } label: {
                Label("8 分钟冲刺", systemImage: "timer")
            }
            .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent))
        }
        .xiaoyaPaperCard(cornerRadius: 18, padding: 18)
    }

    private var previewHeroCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 14) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("新苏教版 2026 春 · 三年级下册预习路线")
                        .font(XiaoyaType.rounded(XiaoyaType.pageTitle, weight: .bold))
                        .foregroundStyle(XiaoyaPalette.ink)
                    Text("先夯实百以内进退位加减地基，再通过「色块拆解盒 ↔ 竖式联动」提前打通三下最核心的计算关：两位数乘两位数。")
                        .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .regular))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                }
                Spacer()
                Button {
                    controller.startSession(mode: .previewLesson, skillId: "g3b_mul_2x2", count: 5)
                } label: {
                    Label("立即预习两位数乘两位数", systemImage: "play.fill")
                }
                .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent))
            }

            HStack(spacing: 10) {
                unitRoadmapPill(unit: "二 · 加法数量关系", note: "乐高线段图建模", ready: true)
                unitRoadmapPill(unit: "三/五 · 年月日与周期", note: "平闰年与余数找周期", ready: true)
                unitRoadmapPill(unit: "四 · 两位数乘两位数", note: "色块盒联动竖式", ready: true)
                unitRoadmapPill(unit: "六 · 长正方形", note: "看图拆周长公式", ready: true)
                unitRoadmapPill(unit: "七 · 分数初步", note: "等分条同分母加减", ready: true)
            }
        }
        .xiaoyaPaperCard(cornerRadius: 20, padding: 20, borderColor: accent.opacity(0.28))
    }

    private func unitRoadmapPill(unit: String, note: String, ready: Bool) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(unit)
                .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .bold))
                .foregroundStyle(ready ? contrast.onPaper : XiaoyaPalette.ink)
            Text(note)
                .font(XiaoyaType.rounded(XiaoyaType.floor, weight: .regular))
                .foregroundStyle(XiaoyaPalette.secondaryInk)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            ready ? accent.opacity(0.11) : XiaoyaPalette.subtleSurface,
            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
        )
    }

    private func trackSection(track: MathStudyTrack, skills: [MathSkillItem]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(track.title)
                .font(XiaoyaType.rounded(XiaoyaType.sectionTitle, weight: .bold))
                .foregroundStyle(XiaoyaPalette.ink)

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 320), spacing: 14)], spacing: 14) {
                ForEach(skills) { skill in
                    skillCard(skill)
                }
            }
        }
    }

    private func skillCard(_ skill: MathSkillItem) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 4) {
                    if !skill.previewUnit.isEmpty {
                        Text(skill.previewUnit)
                            .font(XiaoyaType.rounded(XiaoyaType.floor, weight: .semibold))
                            .foregroundStyle(contrast.onPaper)
                    }
                    Text(skill.title)
                        .font(XiaoyaType.rounded(XiaoyaType.cardTitle, weight: .bold))
                        .foregroundStyle(XiaoyaPalette.ink)
                }
                Spacer()
                Text(skill.available ? skill.scaffoldBadgeText : "二期开放")
                    .font(XiaoyaType.rounded(XiaoyaType.floor, weight: .semibold))
                    .foregroundStyle(skill.available ? contrast.onPaper : XiaoyaPalette.secondaryInk)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(
                        (skill.available ? accent : XiaoyaPalette.ink).opacity(0.10),
                        in: Capsule()
                    )
            }

            Text(skill.subtitle)
                .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .regular))
                .foregroundStyle(XiaoyaPalette.secondaryInk)
                .fixedSize(horizontal: false, vertical: true)

            if skill.available {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("掌握度 \(skill.masteryScore)%")
                            .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                            .foregroundStyle(XiaoyaPalette.ink)
                        Spacer()
                        if skill.attemptsCount > 0 {
                            Text("已练 \(skill.attemptsCount) 题 · 正确率 \(Int(round(skill.accuracy * 100)))%")
                                .font(XiaoyaType.rounded(XiaoyaType.floor, weight: .regular))
                                .foregroundStyle(XiaoyaPalette.secondaryInk)
                        } else {
                            Text("尚未开始")
                                .font(XiaoyaType.rounded(XiaoyaType.floor, weight: .regular))
                                .foregroundStyle(XiaoyaPalette.tertiaryInk)
                        }
                    }

                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(XiaoyaPalette.subtleSurface)
                            Capsule()
                                .fill(accent)
                                .frame(width: geo.size.width * CGFloat(max(0, min(100, skill.masteryScore))) / 100.0)
                        }
                    }
                    .frame(height: 8)
                }

                HStack(spacing: 8) {
                    Button {
                        let mode: MathPracticeMode = skill.track == MathStudyTrack.g3s2Preview.rawValue ? .previewLesson : .skillDrill
                        controller.startSession(mode: mode, skillId: skill.id, count: 6)
                    } label: {
                        Text("按推荐开始")
                    }
                    .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent, compact: true))

                    Spacer()

                    ForEach(1 ... 3, id: \.self) { level in
                        Button("L\(level)") {
                            controller.startSession(mode: .skillDrill, skillId: skill.id, count: 5, scaffoldLevel: level)
                        }
                        .buttonStyle(
                            XiaoyaSecondaryButtonStyle(
                                accent: accent,
                                emphasized: level == skill.scaffoldLevel,
                                compact: true
                            )
                        )
                    }
                }
            }
        }
        .opacity(skill.available ? 1 : 0.72)
        .xiaoyaPaperCard(cornerRadius: 18, padding: 18)
    }
}
