import SwiftUI
import XiaoyaCore
import XiaoyaPlatform
import XiaoyaUI

/// Opened from the English sidebar after the desktop parent PIN challenge.
struct EnglishParentManagement: View {
    @ObservedObject var controller: EnglishStudyController
    let accent: Color
    @Environment(\.dismiss) private var dismiss
    @State private var showingBatch = false
    @State private var showingPin = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Label("英语家长管理", systemImage: "lock.shield")
                    .font(XiaoyaType.rounded(XiaoyaType.pageTitle, weight: .bold))
                Spacer()
                Button("完成") { dismiss() }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
            }
            if let snapshot = controller.snapshot {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        progress(snapshot)
                        planning(snapshot)
                        rules(snapshot.settings)
                    }
                    .padding(.horizontal, 2)
                }
                .sheet(isPresented: $showingBatch) {
                    EnglishBatchPlanSheet(controller: controller, accent: accent)
                }
                .sheet(isPresented: $showingPin) {
                    EnglishWordAddSheet(controller: controller, accent: accent, destination: .calendarDay(snapshot.day))
                }
            } else if controller.isLoading {
                ProgressView("正在读取今日进度…")
            } else {
                Text("暂时无法读取英语学习记录，请检查与家庭后台的连接。")
                Button("重新加载") { Task { await controller.refreshAll() } }
            }
        }
        .padding(22)
        .frame(width: 660, height: 590, alignment: .topLeading)
        .foregroundStyle(XiaoyaPalette.ink)
        .background(XiaoyaPalette.stagePaper)
        .task {
            await controller.refreshAll()
            if !Task.isCancelled { await controller.loadEnglishCalendar() }
        }
    }

    private func progress(_ snapshot: EnglishTodaySnapshot) -> some View {
        let summary = controller.todayStudySummary
        let actual = snapshot.calendarToday?.actual
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("今日学习")
                    .font(XiaoyaType.rounded(XiaoyaType.sectionTitle, weight: .bold))
                Spacer()
                Text(snapshot.day)
                    .foregroundStyle(XiaoyaPalette.secondaryInk)
            }
            if let summary, summary.totalSteps > 0 {
                ProgressView(value: Double(summary.completedSteps), total: Double(summary.totalSteps))
                    .tint(accent)
                Text("完成 \(summary.completedSteps) / \(summary.totalSteps) 项 · 待纸默 \(controller.paperActivities.reduce(0) { $0 + $1.remainingCount }) 词")
                let pending = controller.todayStudyActivities.filter { !$0.isCompleted }.map(\.title)
                if !pending.isEmpty {
                    Text("待完成  " + pending.joined(separator: "、"))
                        .font(XiaoyaType.rounded(XiaoyaType.caption))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                }
            } else {
                Text("今天还没有学习安排")
            }
            if let actual, actual.sessionCount > 0 {
                Text("正式考核 \(actual.sessionCount) 场 · 正确 \(actual.correctCount) 题 · 错误 \(actual.wrongCount) 题")
            }
            XiaoyaHairlineDivider()
            HStack {
                Text("待巩固错词 \(controller.mistakeWords.count) 个")
                Spacer()
                Button("查看错题本") { open(.mistakes) }
                Button("日历与回顾") { open(.calendar) }
            }
            .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .xiaoyaPaperCard(cornerRadius: 16, padding: 16)
    }

    private func planning(_ snapshot: EnglishTodaySnapshot) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("词库与计划")
                .font(XiaoyaType.rounded(XiaoyaType.sectionTitle, weight: .bold))
            Text("可见词书 \(controller.visibleWordbooks.count) 本 · 隐藏 \(controller.hiddenWordbooks.count) 本 · 个人词库 \(snapshot.counts.total) 词")
                .font(XiaoyaType.rounded(XiaoyaType.caption))
                .foregroundStyle(XiaoyaPalette.secondaryInk)
            HStack {
                Button("整理词书与分类") { open(.cards) }
                Button("批量制定计划") { showingBatch = true }
                    .disabled(controller.wordbooks.isEmpty)
                Button("给今天排词") { showingPin = true }
            }
            .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .xiaoyaPaperCard(cornerRadius: 16, padding: 16)
    }

    private func rules(_ settings: EnglishSettings) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("复习与播报设置")
                .font(XiaoyaType.rounded(XiaoyaType.sectionTitle, weight: .bold))
            Text("常规复习间隔  " + settings.ebbinghausIntervals.map { "\($0) 天" }.joined(separator: "、"))
            if let overview = controller.englishCalendar?.overview {
                Text("错词巩固间隔  " + overview.wrongIntervals.map { "\($0) 天" }.joined(separator: "、"))
                Text("每日上限  复习 \(settings.dailyReviewLimit) 词 · 错词 \(overview.dailyWrongLimit) 词")
            }
            let prompt = settings.defaultPromptMode == "zh" ? "中文" : (settings.defaultPromptMode == "en" ? "英文" : "混合")
            Text("默认播报  \(prompt) · \(settings.ttsRepeats) 遍 · \(settings.ttsRate, specifier: "%.2f") 倍速")
            Text(settings.homeworkSyncEnabled ? "已同步到作业塔" : "未开启作业塔同步")
        }
        .font(XiaoyaType.rounded(XiaoyaType.caption))
        .frame(maxWidth: .infinity, alignment: .leading)
        .xiaoyaPaperCard(cornerRadius: 16, padding: 16)
    }

    private func open(_ screen: EnglishStudyScreen) {
        dismiss()
        controller.screen = screen
        if screen == .cards { controller.isShowingFullBookshelf = true }
    }
}
