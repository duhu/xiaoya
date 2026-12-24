import SwiftUI
import XiaoyaCore
import XiaoyaPlatform
import XiaoyaUI

@MainActor
struct EnglishDictationCalendarView: View {
    @ObservedObject var controller: EnglishStudyController
    let accent: Color

    @State private var selectedDayKey: String = ""
    @State private var isShowingBatchPlanner = false
    @State private var isShowingPinWordSheet = false

    private let weekdayHeaders = ["一", "二", "三", "四", "五", "六", "日"]

    private var calendarData: EnglishCalendarResponse? {
        controller.englishCalendar
    }

    private var selectedDayData: EnglishCalendarDay? {
        guard let days = calendarData?.days else { return nil }
        if !selectedDayKey.isEmpty, let match = days.first(where: { $0.day == selectedDayKey }) {
            return match
        }
        return days.first(where: \.isToday) ?? days.first
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            headerBar

            if let data = calendarData {
                HStack(alignment: .top, spacing: 16) {
                    leftCalendarColumn(data: data)
                        .frame(width: 374)

                    rightInspectorColumn(data: data, day: selectedDayData)
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                }
            } else if controller.isLoadingCalendar {
                VStack(spacing: 10) {
                    ProgressView()
                    Text("正在生成英文三轨动态日历…")
                        .font(XiaoyaType.rounded(XiaoyaType.subhead))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 80)
                .xiaoyaPaperCard(cornerRadius: 18, padding: 20)
            } else {
                VStack(spacing: 12) {
                    Image(systemName: "calendar.badge.clock")
                        .font(.system(size: 30, weight: .semibold))
                        .foregroundStyle(accent.opacity(0.75))
                    Text("连接家庭后台后即可查看英文默写与三会动态日历")
                        .font(XiaoyaType.rounded(XiaoyaType.cardTitle, weight: .semibold))
                        .foregroundStyle(XiaoyaPalette.ink)
                    Button("加载日历") {
                        Task { await controller.loadEnglishCalendar() }
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 72)
                .xiaoyaPaperCard(cornerRadius: 18, padding: 20)
            }
        }
        .sheet(isPresented: $isShowingBatchPlanner) {
            EnglishBatchPlanSheet(controller: controller, accent: accent)
        }
        .sheet(isPresented: $isShowingPinWordSheet) {
            EnglishPinWordToDaySheet(
                controller: controller,
                accent: accent,
                targetDay: selectedDayData?.day ?? (calendarData?.today ?? "")
            )
        }
        .onAppear {
            if controller.englishCalendar == nil {
                Task { await controller.loadEnglishCalendar(startDay: controller.calendarStartDay) }
            }
            if selectedDayKey.isEmpty, let today = controller.englishCalendar?.today {
                selectedDayKey = today
            }
        }
        .onChange(of: controller.englishCalendar?.today) { _, newToday in
            if selectedDayKey.isEmpty, let newToday {
                selectedDayKey = newToday
            }
        }
    }

    // MARK: - Top Header (Unique Solid Primary CTA)

    private var headerBar: some View {
        HStack(alignment: .bottom, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("英文默写与三会日历")
                    .font(XiaoyaType.rounded(XiaoyaType.pageTitle, weight: .bold))
                    .foregroundStyle(XiaoyaPalette.ink)
                Text("新学、艾宾浩斯复习与错词 7 次巩固三轨并行；四会词纸上默写，三会词听读认打卡")
                    .font(XiaoyaType.rounded(XiaoyaType.subhead))
                    .foregroundStyle(XiaoyaPalette.secondaryInk)
            }
            Spacer()
            Button {
                isShowingBatchPlanner = true
            } label: {
                Label("批量制定计划", systemImage: "calendar.badge.plus")
            }
            .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent))
        }
    }

    // MARK: - Left 4-Week Calendar & Rules Overview

    private func leftCalendarColumn(data: EnglishCalendarResponse) -> some View {
        let weeks = stride(from: 0, to: data.days.count, by: 7).map { idx in
            Array(data.days[idx..<min(idx + 7, data.days.count)])
        }
        return VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 6) {
                    Text("\(shortMD(data.startDay)) – \(shortMD(data.endDay))")
                        .font(XiaoyaType.mono(XiaoyaType.subhead, weight: .bold))
                        .foregroundStyle(XiaoyaPalette.ink)
                    Spacer()
                    Button {
                        shiftCalendar(days: -14)
                    } label: {
                        Image(systemName: "chevron.left")
                    }
                    .buttonStyle(XiaoyaIconButtonStyle(size: 26, tint: XiaoyaPalette.secondaryInk, circular: false))

                    Button("今天") {
                        selectedDayKey = data.today
                        Task { await controller.loadEnglishCalendar(startDay: nil) }
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))

                    Button {
                        shiftCalendar(days: 14)
                    } label: {
                        Image(systemName: "chevron.right")
                    }
                    .buttonStyle(XiaoyaIconButtonStyle(size: 26, tint: XiaoyaPalette.secondaryInk, circular: false))
                }

                HStack(spacing: 4) {
                    ForEach(weekdayHeaders, id: \.self) { title in
                        Text(title)
                            .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                            .foregroundStyle(XiaoyaPalette.secondaryInk)
                            .frame(maxWidth: .infinity)
                    }
                }

                VStack(spacing: 5) {
                    ForEach(Array(weeks.enumerated()), id: \.offset) { _, week in
                        HStack(spacing: 4) {
                            ForEach(week) { day in
                                calendarDayCell(day: day)
                            }
                        }
                    }
                }
            }
            .xiaoyaPaperCard(cornerRadius: 16, padding: 14)

            overviewCard(ov: data.overview)
        }
    }

    private func calendarDayCell(day: EnglishCalendarDay) -> some View {
        let isSelected = selectedDayData?.day == day.day
        let total = day.counts.total
        let hasWrong = day.counts.wrong > 0
        let hasThree = day.counts.threeSkills > 0

        return Button {
            selectedDayKey = day.day
        } label: {
            VStack(spacing: 3) {
                Text(dayNumberText(day.day))
                    .font(XiaoyaType.mono(13, weight: day.isToday || isSelected ? .bold : .medium))
                    .foregroundStyle(day.isToday ? XiaoyaAccentContrast(accent).onPaper : XiaoyaPalette.ink)

                if total > 0 {
                    Text("\(total)词")
                        .font(XiaoyaType.rounded(XiaoyaType.floor, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(hasWrong ? XiaoyaPalette.statusCoral : XiaoyaPalette.secondaryInk)
                } else if let actual = day.actual, actual.totalCount > 0 {
                    Text("默\(actual.totalCount)")
                        .font(XiaoyaType.rounded(XiaoyaType.floor, weight: .medium))
                        .foregroundStyle(XiaoyaAccentContrast(accent).onPaper)
                } else {
                    Text("—")
                        .font(XiaoyaType.rounded(XiaoyaType.floor))
                        .foregroundStyle(XiaoyaPalette.tertiaryInk)
                }

                HStack(spacing: 3) {
                    if day.counts.fourSkills > 0 {
                        Circle().fill(accent).frame(width: 5, height: 5)
                    }
                    if hasThree {
                        Circle().fill(XiaoyaPalette.statusAmber).frame(width: 5, height: 5)
                    }
                    if hasWrong {
                        Circle().fill(XiaoyaPalette.statusCoral).frame(width: 5, height: 5)
                    }
                }
                .frame(height: 6)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
            .background(
                isSelected
                    ? accent.opacity(0.14)
                    : day.isToday ? accent.opacity(0.06) : XiaoyaPalette.warmPaper.opacity(0.6),
                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(
                        isSelected ? accent.opacity(0.55) : (day.isToday ? accent.opacity(0.35) : XiaoyaPalette.hairline),
                        lineWidth: isSelected ? 1.5 : 1
                    )
            )
        }
        .buttonStyle(.plain)
        .xiaoyaPointerHover()
    }

    private func overviewCard(ov: EnglishCalendarOverview) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("三轨规则与词池")
                .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .semibold))
                .foregroundStyle(XiaoyaPalette.ink)

            HStack(spacing: 10) {
                statPill(title: "四会词", value: "\(ov.fourSkillsWords)", tint: accent)
                Divider().frame(height: 30)
                statPill(title: "三会词", value: "\(ov.threeSkillsWords)", tint: XiaoyaPalette.statusAmber)
                Divider().frame(height: 30)
                statPill(title: "错词巩固", value: "\(ov.wrongCurveWords)", tint: XiaoyaPalette.statusCoral)
            }

            XiaoyaHairlineDivider()

            VStack(alignment: .leading, spacing: 4) {
                Text("复习间隔：\(ov.reviewIntervals.map { "\($0)天" }.joined(separator: " → "))")
                    .font(XiaoyaType.rounded(XiaoyaType.caption))
                    .foregroundStyle(XiaoyaPalette.secondaryInk)
                Text("错词巩固（\(ov.wrongRepeatTarget)次）：\(ov.wrongIntervals.map { "\($0)天" }.joined(separator: " → "))")
                    .font(XiaoyaType.rounded(XiaoyaType.caption))
                    .foregroundStyle(XiaoyaPalette.secondaryInk)
                Text("每日上限：复习 \(ov.dailyReviewLimit) 词 · 错词 \(ov.dailyWrongLimit) 词，超出透明顺延；同日重复练习不跳阶。")
                    .font(XiaoyaType.rounded(XiaoyaType.caption))
                    .foregroundStyle(XiaoyaPalette.tertiaryInk)
            }

            if !ov.missedSlots.isEmpty {
                XiaoyaHairlineDivider()
                VStack(alignment: .leading, spacing: 6) {
                    Text("有 \(ov.missedSlots.count) 组逾期未完成排期")
                        .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                        .foregroundStyle(XiaoyaPalette.statusCoral)
                    ForEach(ov.missedSlots.prefix(3)) { ms in
                        HStack(spacing: 6) {
                            Text("\(XiaoyaTextSanitizer.clean(ms.title))（\(ms.scheduledDay.dropFirst(5)) · \(ms.wordCount)词）")
                                .font(XiaoyaType.rounded(XiaoyaType.caption))
                                .foregroundStyle(XiaoyaPalette.secondaryInk)
                                .lineLimit(1)
                            Spacer()
                            Button("移至今天") {
                                let todayStr = controller.englishCalendar?.today ?? ""
                                Task {
                                    await controller.mutateEnglishCalendar(
                                        EnglishCalendarMutateRequest(action: "reschedule_slot", toDay: todayStr, slotId: ms.id),
                                        successMessage: "已将逾期批次移至今天"
                                    )
                                }
                            }
                            .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                        }
                    }
                }
            }

            if let batches = ov.batches, !batches.isEmpty {
                XiaoyaHairlineDivider()
                VStack(alignment: .leading, spacing: 6) {
                    Text("进行中的批量计划（\(batches.count)）")
                        .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                        .foregroundStyle(XiaoyaPalette.ink)
                    ForEach(batches.prefix(4)) { b in
                        HStack(spacing: 6) {
                            Text("\(XiaoyaTextSanitizer.clean(b.title)) · 剩 \(b.pendingSlots)/\(b.totalSlots) 批")
                                .font(XiaoyaType.rounded(XiaoyaType.caption))
                                .foregroundStyle(XiaoyaPalette.secondaryInk)
                                .lineLimit(1)
                            Spacer()
                            Button("删除") {
                                Task {
                                    await controller.mutateEnglishCalendar(
                                        EnglishCalendarMutateRequest(action: "delete_batch", batchId: b.id),
                                        successMessage: "已删除该批量计划的待完成排期"
                                    )
                                }
                            }
                            .buttonStyle(XiaoyaSecondaryButtonStyle(accent: XiaoyaPalette.statusCoral, compact: true))
                        }
                    }
                }
            }
        }
        .xiaoyaPaperCard(cornerRadius: 16, padding: 14)
    }

    private func statPill(title: String, value: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(XiaoyaType.rounded(XiaoyaType.floor, weight: .medium))
                .foregroundStyle(XiaoyaPalette.secondaryInk)
            Text(value)
                .font(XiaoyaType.rounded(18, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(tint)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 2)
    }

    // MARK: - Right Inspector Column (Four-Skills Dictation + Three-Skills Recognition)

    private func rightInspectorColumn(data: EnglishCalendarResponse, day: EnglishCalendarDay?) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            if let day {
                HStack(alignment: .center, spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 8) {
                            Text(day.day)
                                .font(XiaoyaType.mono(XiaoyaType.sectionTitle, weight: .bold))
                                .foregroundStyle(XiaoyaPalette.ink)
                            if day.isToday {
                                Text("今天")
                                    .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                                    .foregroundStyle(XiaoyaAccentContrast(accent).onPaper)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 2)
                                    .background(accent.opacity(0.13), in: Capsule())
                            }
                        }
                        Text("四会 \(day.counts.fourSkills) 词 · 三会 \(day.counts.threeSkills) 词 · 错词巩固 \(day.counts.wrong) 词")
                            .font(XiaoyaType.rounded(XiaoyaType.caption))
                            .foregroundStyle(XiaoyaPalette.secondaryInk)
                    }
                    Spacer()
                    Button {
                        isShowingPinWordSheet = true
                    } label: {
                        Label("手动加词", systemImage: "plus")
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))

                    if !day.fourSkillsItems.isEmpty || !day.threeSkillsItems.isEmpty {
                        Button("整体顺延 1 天") {
                            Task {
                                await controller.mutateEnglishCalendar(
                                    EnglishCalendarMutateRequest(action: "shift_day", fromDay: day.day, deltaDays: 1),
                                    successMessage: "已将 \(day.day) 排期顺延 1 天"
                                )
                            }
                        }
                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                    }
                }

                XiaoyaHairlineDivider()

                // Track A: Four-Skills Dictation List
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("四会 · 纸上默写清单（\(day.fourSkillsItems.count) 词）")
                                .font(XiaoyaType.rounded(XiaoyaType.cardTitle, weight: .semibold))
                                .foregroundStyle(XiaoyaPalette.ink)
                            Text("要求听·说·读·写，纸上默写后计入艾宾浩斯与错词 7 次巩固曲线")
                                .font(XiaoyaType.rounded(XiaoyaType.caption))
                                .foregroundStyle(XiaoyaPalette.secondaryInk)
                        }
                        Spacer()
                        Button {
                            let ids = day.fourSkillsItems.map(\.id)
                            let scope = EnglishPlanScope(wordIds: ids, includeMastered: true)
                            Task {
                                await controller.startDictation(
                                    kind: "dictation_daily",
                                    scope: scope,
                                    title: "\(day.day) 四会默写",
                                    sessionDay: day.day
                                )
                            }
                        } label: {
                            Label("开始纸上默写", systemImage: "pencil.and.outline")
                        }
                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, emphasized: true, compact: true))
                        .disabled(day.fourSkillsItems.isEmpty)
                    }

                    if day.fourSkillsItems.isEmpty {
                        Text("当日暂无四会默写词，可点右上角「批量制定计划」或「手动加词」。")
                            .font(XiaoyaType.rounded(XiaoyaType.subhead))
                            .foregroundStyle(XiaoyaPalette.tertiaryInk)
                            .padding(.vertical, 8)
                    } else {
                        VStack(spacing: 0) {
                            ForEach(day.fourSkillsItems) { item in
                                calendarWordRow(item: item, day: day)
                                XiaoyaHairlineDivider()
                            }
                        }
                    }
                }

                XiaoyaHairlineDivider()

                // Track B: Three-Skills Recognition Check List
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("三会 · 听读认清单（\(day.threeSkillsItems.count) 词）")
                                .font(XiaoyaType.rounded(XiaoyaType.cardTitle, weight: .semibold))
                                .foregroundStyle(XiaoyaPalette.ink)
                            Text("不考拼写，仅听音选义 + 看完整词与音节跟读自检，同样走艾宾浩斯曲线")
                                .font(XiaoyaType.rounded(XiaoyaType.caption))
                                .foregroundStyle(XiaoyaPalette.secondaryInk)
                        }
                        Spacer()
                        Button {
                            let ids = day.threeSkillsItems.map(\.id)
                            Task {
                                await controller.startRecognitionCheck(
                                    wordIds: ids,
                                    title: "\(day.day) 三会词听读认打卡",
                                    sessionDay: day.day
                                )
                            }
                        } label: {
                            Label("开始听读认打卡", systemImage: "ear.and.waveform")
                        }
                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, emphasized: true, compact: true))
                        .disabled(day.threeSkillsItems.isEmpty)
                    }

                    if day.threeSkillsItems.isEmpty {
                        Text("当日暂无三会词；在「词库」中可将任意词汇一键设为「三会」。")
                            .font(XiaoyaType.rounded(XiaoyaType.subhead))
                            .foregroundStyle(XiaoyaPalette.tertiaryInk)
                            .padding(.vertical, 8)
                    } else {
                        VStack(spacing: 0) {
                            ForEach(day.threeSkillsItems) { item in
                                calendarWordRow(item: item, day: day)
                                XiaoyaHairlineDivider()
                            }
                        }
                    }
                }

                if !day.deferredWrong.isEmpty || !day.deferredReview.isEmpty {
                    XiaoyaHairlineDivider()
                    Text("已透明顺延至次日：错词 \(day.deferredWrong.count) 词 · 复习 \(day.deferredReview.count) 词")
                        .font(XiaoyaType.rounded(XiaoyaType.caption))
                        .foregroundStyle(XiaoyaPalette.tertiaryInk)
                }
            }
        }
        .xiaoyaPaperCard(cornerRadius: 18, padding: 18)
    }

    private func calendarWordRow(item: EnglishCalendarWordItem, day: EnglishCalendarDay) -> some View {
        let isWrongTrack = item.bucket == "wrong" || item.curveTrack == "wrong"
        return HStack(spacing: 10) {
            Button {
                controller.speakWord(item.word)
            } label: {
                Image(systemName: "speaker.wave.2")
                    .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                    .foregroundStyle(XiaoyaAccentContrast(accent).onPaper)
                    .frame(width: 28, height: 28)
                    .background(XiaoyaPalette.warmPaper, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .buttonStyle(.plain)
            .xiaoyaPointerHover()

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    EnglishWordWithSyllablesView(
                        word: item.word,
                        chunks: item.displayChunks,
                        accent: accent,
                        wordFontSize: XiaoyaType.body,
                        syllableSize: .mini
                    )
                    if !item.phoneticUs.isEmpty {
                        Text(item.phoneticUs)
                            .font(XiaoyaType.mono(XiaoyaType.caption, weight: .regular))
                            .foregroundStyle(XiaoyaPalette.tertiaryInk)
                    }
                }
                Text("\(XiaoyaTextSanitizer.clean(item.zhSummary))\(item.tagUnit.isEmpty ? "" : " · \(XiaoyaTextSanitizer.clean(item.tagUnit))")")
                    .font(XiaoyaType.rounded(XiaoyaType.caption))
                    .foregroundStyle(XiaoyaPalette.secondaryInk)
                    .lineLimit(1)
            }

            Spacer()

            Text(XiaoyaTextSanitizer.clean(item.reason))
                .font(XiaoyaType.rounded(XiaoyaType.floor, weight: .semibold))
                .foregroundStyle(isWrongTrack ? XiaoyaPalette.statusCoral : XiaoyaPalette.secondaryInk)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(
                    (isWrongTrack ? XiaoyaPalette.statusCoral : XiaoyaPalette.tertiaryInk).opacity(0.10),
                    in: Capsule()
                )

            Menu {
                Button("移到次日") {
                    let next = addDays(to: day.day, delta: 1)
                    Task {
                        await controller.mutateEnglishCalendar(
                            EnglishCalendarMutateRequest(action: "move_word", wordId: item.id, fromDay: day.day, toDay: next),
                            successMessage: "已将「\(item.word)」移至 \(next)"
                        )
                    }
                }
                Button("移出当日排期", role: .destructive) {
                    Task {
                        await controller.mutateEnglishCalendar(
                            EnglishCalendarMutateRequest(action: "remove_word", wordId: item.id, day: day.day),
                            successMessage: "已将「\(item.word)」移出当日排期"
                        )
                    }
                }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .foregroundStyle(XiaoyaPalette.tertiaryInk)
            }
            .menuStyle(.borderlessButton)
            .frame(width: 24)
        }
        .padding(.vertical, 8)
    }

    // MARK: - Date Helpers

    private func shiftCalendar(days: Int) {
        let base = controller.englishCalendar?.startDay ?? (controller.englishCalendar?.today ?? "")
        let next = addDays(to: base, delta: days)
        Task { await controller.loadEnglishCalendar(startDay: next) }
    }

    private func addDays(to dayStr: String, delta: Int) -> String {
        let df = DateFormatter()
        df.calendar = Calendar(identifier: .gregorian)
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "yyyy-MM-dd"
        guard let d = df.date(from: dayStr),
              let shifted = Calendar(identifier: .gregorian).date(byAdding: .day, value: delta, to: d) else {
            return dayStr
        }
        return df.string(from: shifted)
    }

    private func shortMD(_ dayStr: String) -> String {
        let parts = dayStr.split(separator: "-")
        guard parts.count == 3 else { return dayStr }
        return "\(parts[1])/\(parts[2])"
    }

    private func dayNumberText(_ dayStr: String) -> String {
        let parts = dayStr.split(separator: "-")
        guard parts.count == 3, let n = Int(parts[2]) else { return dayStr }
        return "\(n)"
    }
}

// MARK: - Batch Plan Builder Sheet (Dry-Run Preview + Commit)

private struct EnglishBatchPlanSheet: View {
    @ObservedObject var controller: EnglishStudyController
    let accent: Color
    @Environment(\.dismiss) private var dismiss

    @State private var selectedBookCode: String = ""
    @State private var selectedUnits: Set<String> = []
    @State private var startDay: String = ""
    @State private var repeatMode: String = "weekdays"
    @State private var selectedWeekdays: Set<Int> = [1, 3, 5]
    @State private var intervalDays: Int = 2
    @State private var dailyWordCount: Int = 10
    @State private var skipMastered: Bool = true
    @State private var wrongPreset: String = "standard" // "standard" | "sprint"
    @State private var preview: EnglishBatchPlanResponse? = nil
    @State private var isBusy = false

    private var activeBook: EnglishWordbookSummary? {
        controller.wordbooks.first(where: { $0.code == selectedBookCode })
    }

    private var wrongIntervals: [Int] {
        wrongPreset == "sprint" ? [1, 1, 2, 3, 5, 7, 15] : [1, 2, 4, 7, 15, 30, 60]
    }

    private var reviewIntervals: [Int] {
        wrongPreset == "sprint" ? [1, 2, 3, 5, 7, 15] : [1, 2, 4, 7, 15, 30]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("批量制定英文学习与默写计划")
                        .font(XiaoyaType.rounded(XiaoyaType.sectionTitle, weight: .bold))
                        .foregroundStyle(XiaoyaPalette.ink)
                    Text("自动按四会（纸上默写）与三会（听读认）分轨排入日历，并开启错词 7 次艾宾浩斯巩固")
                        .font(XiaoyaType.rounded(XiaoyaType.caption))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                }
                Spacer()
                Button("取消") { dismiss() }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
            }

            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("教材词书")
                        .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                    Picker("", selection: $selectedBookCode) {
                        ForEach(controller.wordbooks) { wb in
                            Text("\(wb.title) (\(wb.wordCount)词)").tag(wb.code)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 230)
                    .onChange(of: selectedBookCode) { _, _ in
                        selectedUnits = []
                        preview = nil
                    }
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("开始日期")
                        .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                    TextField("YYYY-MM-DD", text: $startDay)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 130)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("每次词数")
                        .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                    Stepper("\(dailyWordCount) 词", value: $dailyWordCount, in: 3...40)
                }
            }

            if let units = activeBook?.units, !units.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("选择单元（不选则默认全书）")
                        .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(units) { u in
                                let picked = selectedUnits.contains(u.unitTag)
                                Button {
                                    if picked { selectedUnits.remove(u.unitTag) } else { selectedUnits.insert(u.unitTag) }
                                    preview = nil
                                } label: {
                                    Text("\(u.unitTag) (\(u.count))")
                                        .font(XiaoyaType.rounded(XiaoyaType.caption, weight: picked ? .semibold : .medium))
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 5)
                                        .foregroundStyle(picked ? XiaoyaAccentContrast(accent).onPaper : XiaoyaPalette.secondaryInk)
                                        .background(picked ? accent.opacity(0.14) : XiaoyaPalette.subtleSurface, in: Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }

            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("排期节奏")
                        .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                    Picker("", selection: $repeatMode) {
                        Text("单次").tag("once")
                        Text("每天").tag("daily")
                        Text("每周指定日").tag("weekdays")
                        Text("每隔 N 天").tag("every_n")
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 300)
                }

                if repeatMode == "every_n" {
                    Stepper("每 \(intervalDays) 天", value: $intervalDays, in: 2...30)
                } else if repeatMode == "weekdays" {
                    HStack(spacing: 4) {
                        ForEach([(1, "一"), (2, "二"), (3, "三"), (4, "四"), (5, "五"), (6, "六"), (7, "日")], id: \.0) { wd, label in
                            let on = selectedWeekdays.contains(wd)
                            Button(label) {
                                if on { selectedWeekdays.remove(wd) } else { selectedWeekdays.insert(wd) }
                            }
                            .buttonStyle(.plain)
                            .font(XiaoyaType.rounded(XiaoyaType.caption, weight: on ? .bold : .medium))
                            .frame(width: 26, height: 26)
                            .foregroundStyle(on ? Color.white : XiaoyaPalette.secondaryInk)
                            .background(on ? accent : XiaoyaPalette.subtleSurface, in: Circle())
                        }
                    }
                }
            }

            HStack(spacing: 14) {
                Picker("复习与错词7次曲线", selection: $wrongPreset) {
                    Text("标准艾宾浩斯（错词 1·2·4·7·15·30·60天）").tag("standard")
                    Text("考前冲刺（错词 1·1·2·3·5·7·15天）").tag("sprint")
                }
                .frame(width: 380)

                Toggle("跳过已掌握词", isOn: $skipMastered)
                    .toggleStyle(.checkbox)
            }

            if let preview {
                VStack(alignment: .leading, spacing: 6) {
                    Text("排期预览：共 \(preview.totalWords) 词，拆分为 \(preview.slotCount) 天")
                        .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .semibold))
                        .foregroundStyle(XiaoyaPalette.ink)
                    ScrollView(.vertical) {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(preview.slots.prefix(12)) { s in
                                HStack {
                                    Text(s.day)
                                        .font(XiaoyaType.mono(XiaoyaType.caption, weight: .semibold))
                                    Text("共 \(s.totalCount) 词（四会 \(s.fourSkillsCount) · 三会 \(s.threeSkillsCount)）")
                                        .font(XiaoyaType.rounded(XiaoyaType.caption))
                                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                                    Spacer()
                                    Text(s.words.prefix(4).joined(separator: ", "))
                                        .font(XiaoyaType.rounded(XiaoyaType.caption))
                                        .foregroundStyle(XiaoyaPalette.tertiaryInk)
                                        .lineLimit(1)
                                }
                            }
                        }
                    }
                    .frame(maxHeight: 130)
                    .padding(10)
                    .background(XiaoyaPalette.warmPaper, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
            }

            HStack {
                Button(isBusy ? "计算中…" : "预览排期") {
                    Task { await runPlan(dryRun: true) }
                }
                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent))
                .disabled(isBusy || selectedBookCode.isEmpty)

                Spacer()

                Button(isBusy ? "写入日历…" : "确认写入日历") {
                    Task {
                        let ok = await runPlan(dryRun: false)
                        if ok { dismiss() }
                    }
                }
                .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent))
                .disabled(isBusy || selectedBookCode.isEmpty)
            }
        }
        .padding(22)
        .frame(width: 640)
        .background(XiaoyaPalette.stagePaper)
        .onAppear {
            if selectedBookCode.isEmpty {
                selectedBookCode = controller.wordbooks.first?.code ?? ""
            }
            if startDay.isEmpty {
                startDay = controller.englishCalendar?.today ?? controller.snapshot?.day ?? ""
            }
        }
    }

    @discardableResult
    private func runPlan(dryRun: Bool) async -> Bool {
        isBusy = true
        defer { isBusy = false }
        let req = EnglishBatchPlanRequest(
            book: selectedBookCode,
            units: Array(selectedUnits).sorted(),
            startDay: startDay,
            repeatMode: repeatMode,
            weekdays: selectedWeekdays.isEmpty ? [1, 3, 5] : selectedWeekdays.sorted(),
            intervalDays: intervalDays,
            dailyWordCount: dailyWordCount,
            skipMastered: skipMastered,
            reviewIntervals: reviewIntervals,
            wrongIntervals: wrongIntervals,
            dryRun: dryRun
        )
        if let res = await controller.createBatchPlan(req) {
            if dryRun {
                preview = res
            }
            return true
        }
        return false
    }
}

// MARK: - Pin Existing Word To Selected Calendar Day Sheet

private struct EnglishPinWordToDaySheet: View {
    @ObservedObject var controller: EnglishStudyController
    let accent: Color
    let targetDay: String
    @Environment(\.dismiss) private var dismiss

    @State private var searchText: String = ""

    private var filteredWords: [EnglishWordItem] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let source = controller.words
        guard !q.isEmpty else { return Array(source.prefix(40)) }
        return Array(source.filter {
            $0.normalizedWord.contains(q) || $0.zhSummary.lowercased().contains(q)
        }.prefix(40))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("手动加词到 \(targetDay)")
                    .font(XiaoyaType.rounded(XiaoyaType.sectionTitle, weight: .bold))
                    .foregroundStyle(XiaoyaPalette.ink)
                Spacer()
                Button("完成") { dismiss() }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
            }

            TextField("搜索已有单词加入当日日历", text: $searchText)
                .textFieldStyle(.roundedBorder)

            ScrollView(.vertical) {
                LazyVStack(spacing: 0) {
                    ForEach(filteredWords) { word in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(word.word)
                                    .font(XiaoyaType.rounded(XiaoyaType.body, weight: .semibold))
                                    .foregroundStyle(XiaoyaPalette.ink)
                                Text("\(word.zhSummary) · \(word.masteryLevelLabel)")
                                    .font(XiaoyaType.rounded(XiaoyaType.caption))
                                    .foregroundStyle(XiaoyaPalette.secondaryInk)
                            }
                            Spacer()
                            Button("加入") {
                                Task { await controller.pinWordToCalendar(word, day: targetDay) }
                            }
                            .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                        }
                        .padding(.vertical, 7)
                        XiaoyaHairlineDivider()
                    }
                }
            }
            .frame(height: 280)
        }
        .padding(20)
        .frame(width: 460)
        .background(XiaoyaPalette.stagePaper)
    }
}
