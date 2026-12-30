import AppKit
import SwiftUI
import XiaoyaCore
import XiaoyaUI

/// Modal sheet inspired by weak-point clustered mistake review:
/// Ranks weak knowledge points (with wrong counts) & habitual error patterns,
/// offering one-click targeted screen packs, scaffold drills, or A4 paper drills.
@MainActor
struct MathWeakPointsPickerSheet: View {
    @ObservedObject var controller: MathStudyController
    let accent: Color

    @State private var dimension: DimensionTab = .knowledgePoint
    @State private var expandedId: String?

    private var contrast: XiaoyaAccentContrast { XiaoyaAccentContrast(accent) }

    private enum DimensionTab: String, CaseIterable {
        case knowledgePoint = "按薄弱知识点排行"
        case errorPattern = "按习惯性错因排行"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            // Header
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("请选择薄弱点进行定制练习")
                        .font(XiaoyaType.rounded(XiaoyaType.pageTitle, weight: .bold))
                        .foregroundStyle(XiaoyaPalette.ink)
                    Text("自动汇总试卷错题本 + 屏幕拆解 + 纸笔计算单的出错次数，一次集中击穿一个薄弱点")
                        .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .medium))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                }

                Spacer()

                Button {
                    controller.showWeakPointsSheet = false
                } label: {
                    Image(systemName: "xmark")
                        .font(XiaoyaType.rounded(14, weight: .bold))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                        .frame(width: 32, height: 32)
                        .background(XiaoyaPalette.subtleSurface, in: Circle())
                }
                .buttonStyle(.plain)
            }

            // Dimension switcher + status
            HStack(spacing: 10) {
                ForEach(DimensionTab.allCases, id: \.self) { tab in
                    Button(tab.rawValue) {
                        dimension = tab
                    }
                    .buttonStyle(
                        XiaoyaSecondaryButtonStyle(
                            accent: accent,
                            emphasized: dimension == tab,
                            compact: true
                        )
                    )
                }
                Spacer()
                if controller.isCreatingWeakPack {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text("正在组装 3 关靶向练习包…")
                            .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                            .foregroundStyle(contrast.onPaper)
                    }
                } else {
                    Button {
                        controller.refreshWeakPoints()
                    } label: {
                        Label("刷新排行", systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                }
            }

            // Body list
            if controller.isLoadingWeakPoints && controller.weakPoints == nil {
                VStack(spacing: 10) {
                    ProgressView()
                    Text("正在分析数学错题薄弱点…")
                        .font(XiaoyaType.rounded(XiaoyaType.body, weight: .medium))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                }
                .frame(maxWidth: .infinity, minHeight: 280)
            } else if dimension == .knowledgePoint {
                kpListView
            } else {
                errorPatternListView
            }
        }
        .padding(24)
        .frame(minWidth: 720, idealWidth: 780, minHeight: 540, idealHeight: 620)
        .background(XiaoyaPalette.warmPaper)
    }

    @ViewBuilder
    private var kpListView: some View {
        let items = controller.weakPoints?.knowledgeWeakPoints ?? []
        if items.isEmpty {
            emptyBox(
                title: "目前还没有高频薄弱知识点",
                subtitle: "在作业台批改试卷、完成过程拆解或纸笔计算单后，系统会自动按知识点统计出错次数并生成定制练习。"
            )
        } else {
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 10) {
                    ForEach(items) { wp in
                        kpRowCard(wp)
                    }
                }
                .padding(.bottom, 8)
            }
        }
    }

    private func kpRowCard(_ wp: MathWeakPointSummary) -> some View {
        let isExpanded = expandedId == wp.id
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 14) {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 8) {
                        Text(wp.name)
                            .font(XiaoyaType.rounded(17, weight: .bold))
                            .foregroundStyle(XiaoyaPalette.ink)
                        if let stage = wp.gradeStage, !stage.isEmpty {
                            Text(stage.replacingOccurrences(of: "小学", with: ""))
                                .font(XiaoyaType.rounded(XiaoyaType.floor, weight: .semibold))
                                .foregroundStyle(XiaoyaPalette.secondaryInk)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 2)
                                .background(XiaoyaPalette.subtleSurface, in: Capsule())
                        }
                    }

                    HStack(spacing: 12) {
                        Text("出错：\(wp.totalWrongCount) 次")
                            .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .bold))
                            .foregroundStyle(XiaoyaPalette.statusCoral)

                        if wp.activeMistakeCount > 0 {
                            Text("未掌握原题 \(wp.activeMistakeCount) 道")
                                .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .medium))
                                .foregroundStyle(XiaoyaPalette.secondaryInk)
                        }
                        if wp.calcWrongCount > 0 {
                            Text("计算错 \(wp.calcWrongCount) 次")
                                .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .medium))
                                .foregroundStyle(XiaoyaPalette.secondaryInk)
                        }
                        if wp.availableBankCount > 0 {
                            Text("题库同考点新题 \(wp.availableBankCount) 道")
                                .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                                .foregroundStyle(contrast.onPaper)
                        }
                    }

                    if let note = wp.savedPitfallNote, !note.isEmpty {
                        HStack(spacing: 6) {
                            Image(systemName: "bookmark.fill")
                                .font(XiaoyaType.rounded(13, weight: .semibold))
                                .foregroundStyle(XiaoyaPalette.statusAmber)
                            Text("上次自写防坑：\(note)")
                                .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .medium))
                                .foregroundStyle(XiaoyaPalette.ink)
                                .lineLimit(1)
                        }
                    }
                }

                Spacer(minLength: 10)

                HStack(spacing: 8) {
                    if let sid = wp.mappedSkillId, !sid.isEmpty {
                        Button {
                            controller.showWeakPointsSheet = false
                            controller.startSession(mode: .skillDrill, skillId: sid, count: 6, scaffoldLevel: 1)
                        } label: {
                            Label("拆步骤", systemImage: "puzzlepiece.extension")
                        }
                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                        .disabled(controller.isCreatingWeakPack)

                        Button {
                            controller.startWeakPointPack(dimension: "kp", targetKey: wp.id, delivery: "paper", count: 12)
                        } label: {
                            Label("打 A4 单", systemImage: "printer")
                        }
                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                        .disabled(controller.isCreatingWeakPack)
                    }

                    Button {
                        controller.startWeakPointPack(dimension: "kp", targetKey: wp.id, delivery: "screen", count: 6)
                    } label: {
                        Text("去练习")
                            .padding(.horizontal, 8)
                    }
                    .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent, compact: true))
                    .disabled(controller.isCreatingWeakPack)
                }
            }

            if let samples = wp.sampleMistakes, !samples.isEmpty {
                Button {
                    expandedId = isExpanded ? nil : wp.id
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                            .font(XiaoyaType.rounded(13, weight: .semibold))
                        Text(isExpanded ? "收起同类错题并排对比" : "并排对比这 \(samples.count) 道错题，15 秒找出共同坑点")
                            .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                    }
                    .foregroundStyle(contrast.onPaper)
                }
                .buttonStyle(.plain)

                if isExpanded {
                    VStack(alignment: .leading, spacing: 10) {
                        if let tips = wp.suggestedTips, !tips.isEmpty {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(spacing: 6) {
                                    Image(systemName: "lightbulb.fill")
                                        .font(XiaoyaType.rounded(13, weight: .semibold))
                                        .foregroundStyle(XiaoyaPalette.statusAmber)
                                    Text("这几道错题的共同防坑规律")
                                        .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .bold))
                                        .foregroundStyle(XiaoyaPalette.ink)
                                }
                                ForEach(tips.prefix(2), id: \.self) { tip in
                                    Text("· \(tip)")
                                        .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .medium))
                                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                                }
                            }
                            .padding(10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(XiaoyaPalette.statusAmber.opacity(0.09), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }

                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                            ForEach(samples) { sample in
                                VStack(alignment: .leading, spacing: 6) {
                                    HStack(spacing: 6) {
                                        let pageStr = (sample.pageNo ?? 0) > 0 ? "第\(sample.pageNo ?? 0)页" : ""
                                        let qnoStr = (sample.questionNo?.isEmpty == false) ? " \(sample.questionNo!)题" : ""
                                        Text("\(sample.source.isEmpty ? "错题本" : sample.source) \(pageStr)\(qnoStr)".trimmingCharacters(in: .whitespaces))
                                            .font(XiaoyaType.rounded(XiaoyaType.floor, weight: .semibold))
                                            .foregroundStyle(XiaoyaPalette.secondaryInk)
                                            .lineLimit(1)
                                        Spacer()
                                        Text("Lv.\(sample.mastery)")
                                            .font(XiaoyaType.mono(XiaoyaType.floor, weight: .bold))
                                            .foregroundStyle(XiaoyaPalette.statusAmber)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(XiaoyaPalette.statusAmber.opacity(0.12), in: Capsule())
                                    }

                                    Text(sample.question)
                                        .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                                        .foregroundStyle(XiaoyaPalette.ink)
                                        .lineLimit(3)
                                        .fixedSize(horizontal: false, vertical: true)

                                    if let figPaths = sample.figureAssetPaths, !figPaths.isEmpty {
                                        MathAssetImageGallery(
                                            controller: controller,
                                            paths: Array(figPaths.prefix(1)),
                                            caption: "原题图",
                                            accent: accent
                                        )
                                    }

                                    if let wrong = sample.myAnswer, !wrong.isEmpty {
                                        Text("当时错写成：\(wrong)")
                                            .font(XiaoyaType.rounded(XiaoyaType.floor, weight: .semibold))
                                            .foregroundStyle(XiaoyaPalette.statusCoral)
                                            .lineLimit(1)
                                    }

                                    if let reasons = sample.reasons, !reasons.isEmpty {
                                        HStack(spacing: 4) {
                                            ForEach(reasons.prefix(2), id: \.self) { reason in
                                                Text(reason)
                                                    .font(XiaoyaType.rounded(XiaoyaType.floor, weight: .medium))
                                                    .foregroundStyle(XiaoyaPalette.statusCoral)
                                                    .padding(.horizontal, 6)
                                                    .padding(.vertical, 2)
                                                    .background(XiaoyaPalette.statusCoral.opacity(0.09), in: Capsule())
                                            }
                                        }
                                    }
                                }
                                .padding(10)
                                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                                .background(XiaoyaPalette.subtleSurface, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                                        .stroke(XiaoyaPalette.hairline, lineWidth: 1)
                                )
                            }
                        }
                    }
                }
            }
        }
        .padding(16)
        .background(Color.white, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(XiaoyaPalette.hairline, lineWidth: 1)
        )
    }

    @ViewBuilder
    private var errorPatternListView: some View {
        let errors = controller.weakPoints?.errorWeakPoints ?? []
        if errors.isEmpty {
            emptyBox(
                title: "目前没有反复出现的习惯性错因",
                subtitle: "当出现漏进位、忘借位、从左往右抢跑、商中间漏 0 等同类错误时，这里会自动按习惯性错因排行。"
            )
        } else {
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 10) {
                    ForEach(errors) { err in
                        HStack(alignment: .center, spacing: 14) {
                            VStack(alignment: .leading, spacing: 5) {
                                HStack(spacing: 8) {
                                    Image(systemName: "ant.fill")
                                        .font(XiaoyaType.rounded(14, weight: .semibold))
                                        .foregroundStyle(err.isActive ? XiaoyaPalette.statusCoral : XiaoyaPalette.secondaryInk)
                                    Text(err.name)
                                        .font(XiaoyaType.rounded(17, weight: .bold))
                                        .foregroundStyle(XiaoyaPalette.ink)
                                    Text("出错：\(err.totalWrongCount) 次")
                                        .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .bold))
                                        .foregroundStyle(XiaoyaPalette.statusCoral)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 2)
                                        .background(XiaoyaPalette.statusCoral.opacity(0.10), in: Capsule())
                                }

                                Text(err.prescription)
                                    .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .regular))
                                    .foregroundStyle(XiaoyaPalette.secondaryInk)
                                    .fixedSize(horizontal: false, vertical: true)
                            }

                            Spacer(minLength: 10)

                            HStack(spacing: 8) {
                                if let monId = err.activeMonsterId, !monId.isEmpty {
                                    Button("拆解围剿") {
                                        controller.showWeakPointsSheet = false
                                        controller.startSession(mode: .monsterHunt, count: 6, monsterId: monId)
                                    }
                                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, emphasized: true, compact: true))
                                }

                                Button("去练习") {
                                    controller.startWeakPointPack(dimension: "error", targetKey: err.errorCode, delivery: "screen", count: 6)
                                }
                                .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent, compact: true))
                                .disabled(controller.isCreatingWeakPack)
                            }
                        }
                        .padding(16)
                        .background(Color.white, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .stroke(XiaoyaPalette.hairline, lineWidth: 1)
                        )
                    }
                }
                .padding(.bottom, 8)
            }
        }
    }

    private func emptyBox(title: String, subtitle: String) -> some View {
        VStack(spacing: 10) {
            Image(systemName: "checkmark.seal.fill")
                .font(XiaoyaType.rounded(34, weight: .semibold))
                .foregroundStyle(contrast.onPaper)
            Text(title)
                .font(XiaoyaType.rounded(XiaoyaType.cardTitle, weight: .bold))
                .foregroundStyle(XiaoyaPalette.ink)
            Text(subtitle)
                .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .regular))
                .foregroundStyle(XiaoyaPalette.secondaryInk)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 460)
        }
        .frame(maxWidth: .infinity, minHeight: 280)
        .background(Color.white, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

/// Reusable async image frame for original math question figures, solution diagrams,
/// and child handwritten answer crops, with tap-to-zoom clarity.
@MainActor
struct MathAssetImageGallery: View {
    @ObservedObject var controller: MathStudyController
    let paths: [String]
    let caption: String
    let accent: Color

    @State private var zoomedPath: String?

    var body: some View {
        if !paths.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "photo.on.rectangle")
                        .font(XiaoyaType.rounded(13, weight: .semibold))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                    Text(caption)
                        .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                }

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(paths, id: \.self) { path in
                            Group {
                                if let image = controller.assetImages[path] {
                                    Button {
                                        zoomedPath = path
                                    } label: {
                                        Image(nsImage: image)
                                            .resizable()
                                            .scaledToFit()
                                            .frame(maxWidth: 420, maxHeight: 220)
                                            .padding(6)
                                            .background(Color.white, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                                    .stroke(XiaoyaPalette.hairline, lineWidth: 1)
                                            )
                                    }
                                    .buttonStyle(.plain)
                                    .help("点击放大查看原图")
                                } else {
                                    HStack(spacing: 8) {
                                        ProgressView().controlSize(.small)
                                        Text("加载题目配图…")
                                            .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .medium))
                                            .foregroundStyle(XiaoyaPalette.secondaryInk)
                                    }
                                    .frame(width: 200, height: 110)
                                    .background(XiaoyaPalette.subtleSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                    .onAppear {
                                        controller.loadAssetImageIfNeeded(path)
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .sheet(isPresented: Binding(
                get: { zoomedPath != nil },
                set: { if !$0 { zoomedPath = nil } }
            )) {
                if let p = zoomedPath, let img = controller.assetImages[p] {
                    VStack(spacing: 12) {
                        HStack {
                            Text(caption)
                                .font(XiaoyaType.rounded(XiaoyaType.cardTitle, weight: .bold))
                                .foregroundStyle(XiaoyaPalette.ink)
                            Spacer()
                            Button("关闭") {
                                zoomedPath = nil
                            }
                            .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                        }
                        ScrollView([.horizontal, .vertical]) {
                            Image(nsImage: img)
                                .resizable()
                                .scaledToFit()
                                .frame(maxWidth: 880, maxHeight: 620)
                                .padding(8)
                                .background(Color.white, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                    }
                    .padding(20)
                    .frame(minWidth: 680, minHeight: 480)
                    .background(XiaoyaPalette.warmPaper)
                }
            }
        }
    }
}
