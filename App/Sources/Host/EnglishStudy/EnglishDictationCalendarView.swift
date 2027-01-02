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
        let missedCount = day.counts.missedSlots ?? 0
        let trainCount = day.counts.trainingSessions ?? 0
        let hasMissed = missedCount > 0
        let isSkipped = !day.isPast && day.isSkippedDay

        return Button {
            selectedDayKey = day.day
        } label: {
            VStack(spacing: 3) {
                Text(dayNumberText(day.day))
                    .font(XiaoyaType.mono(13, weight: day.isToday || isSelected ? .bold : .medium))
                    .foregroundStyle(day.isToday ? XiaoyaAccentContrast(accent).onPaper : XiaoyaPalette.ink)

                if day.isPast {
                    if total > 0 {
                        Text("默\(total)")
                            .font(XiaoyaType.rounded(XiaoyaType.floor, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(hasMissed ? XiaoyaPalette.statusCoral : XiaoyaAccentContrast(accent).onPaper)
                    } else if hasMissed {
                        Text("漏\(missedCount)批")
                            .font(XiaoyaType.rounded(XiaoyaType.floor, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(XiaoyaPalette.statusCoral)
                    } else if trainCount > 0 {
                        Text("练\(trainCount)场")
                            .font(XiaoyaType.rounded(XiaoyaType.floor, weight: .medium))
                            .monospacedDigit()
                            .foregroundStyle(XiaoyaPalette.secondaryInk)
                    } else {
                        Text("—")
                            .font(XiaoyaType.rounded(XiaoyaType.floor))
                            .foregroundStyle(XiaoyaPalette.tertiaryInk)
                    }
                } else if isSkipped {
                    Text("休")
                        .font(XiaoyaType.rounded(XiaoyaType.floor, weight: .semibold))
                        .foregroundStyle(XiaoyaPalette.statusAmber)
                } else if total > 0 {
                    Text("\(total)词")
                        .font(XiaoyaType.rounded(XiaoyaType.floor, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(hasWrong ? XiaoyaPalette.statusCoral : XiaoyaPalette.secondaryInk)
                } else if let rps = day.reviewPlans, !rps.isEmpty {
                    Text("\(rps.count)计划")
                        .font(XiaoyaType.rounded(XiaoyaType.floor, weight: .medium))
                        .foregroundStyle(XiaoyaPalette.statusAmber)
                } else {
                    Text("—")
                        .font(XiaoyaType.rounded(XiaoyaType.floor))
                        .foregroundStyle(XiaoyaPalette.tertiaryInk)
                }

                HStack(spacing: 3) {
                    if day.isPast ? (total > 0) : (day.counts.fourSkills > 0) {
                        Circle().fill(accent).frame(width: 5, height: 5)
                    }
                    if day.isPast ? (trainCount > 0) : hasThree {
                        Circle().fill(XiaoyaPalette.statusAmber).frame(width: 5, height: 5)
                    }
                    if hasWrong || hasMissed {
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
                    : hasMissed
                        ? XiaoyaPalette.statusCoral.opacity(0.08)
                        : isSkipped
                            ? XiaoyaPalette.statusAmber.opacity(0.08)
                            : day.isToday ? accent.opacity(0.06) : XiaoyaPalette.warmPaper.opacity(0.6),
                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(
                        isSelected
                            ? accent.opacity(0.55)
                            : hasMissed
                                ? XiaoyaPalette.statusCoral.opacity(0.45)
                                : isSkipped
                                    ? XiaoyaPalette.statusAmber.opacity(0.45)
                                    : (day.isToday ? accent.opacity(0.35) : XiaoyaPalette.hairline),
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
                            if let wids = ms.wordIds, !wids.isEmpty {
                                let isThreeOnly = (ms.fourSkillsCount ?? 1) == 0 && (ms.threeSkillsCount ?? 0) > 0
                                Button(isThreeOnly ? "补三会打卡" : "立即补默") {
                                    Task {
                                        await controller.startCatchUpSlot(
                                            wordIds: wids,
                                            title: ms.title,
                                            isThreeSkillsOnly: isThreeOnly
                                        )
                                    }
                                }
                                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: XiaoyaPalette.statusCoral, compact: true))
                            }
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
                if day.isPast {
                    pastDayInspector(data: data, day: day)
                } else {
                    activeOrFutureDayInspector(data: data, day: day)
                }
            }
        }
        .xiaoyaPaperCard(cornerRadius: 18, padding: 18)
    }

    private func pastDayInspector(data: EnglishCalendarResponse, day: EnglishCalendarDay) -> some View {
        let missedSlots = (day.slots ?? []).filter(\.isMissed)
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 8) {
                        Text(day.day)
                            .font(XiaoyaType.mono(XiaoyaType.sectionTitle, weight: .bold))
                            .foregroundStyle(XiaoyaPalette.ink)
                        Text("历史回顾")
                            .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                            .foregroundStyle(XiaoyaPalette.secondaryInk)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 2)
                            .background(XiaoyaPalette.subtleSurface, in: Capsule())
                    }
                    if let act = day.actual {
                        let trainText = (act.trainingSessionCount ?? 0) > 0 ? " · 专项训练 \(act.trainingSessionCount ?? 0) 场" : ""
                        Text("正式默写/打卡 \(act.totalCount) 词（对 \(act.correctCount) · 错 \(act.wrongCount)）\(trainText)")
                            .font(XiaoyaType.rounded(XiaoyaType.caption))
                            .foregroundStyle(XiaoyaPalette.secondaryInk)
                    } else {
                        Text("当日暂无默写或训练记录")
                            .font(XiaoyaType.rounded(XiaoyaType.caption))
                            .foregroundStyle(XiaoyaPalette.tertiaryInk)
                    }
                }
                Spacer()
            }

            if !missedSlots.isEmpty {
                XiaoyaHairlineDivider()
                VStack(alignment: .leading, spacing: 8) {
                    Text("当日逾期未完成批次（\(missedSlots.count)）")
                        .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .semibold))
                        .foregroundStyle(XiaoyaPalette.statusCoral)
                    ForEach(missedSlots) { ms in
                        HStack(spacing: 8) {
                            Text("\(XiaoyaTextSanitizer.clean(ms.title))（\(ms.wordCount) 词 · 四会 \(ms.fourSkillsCount) · 三会 \(ms.threeSkillsCount)）")
                                .font(XiaoyaType.rounded(XiaoyaType.caption))
                                .foregroundStyle(XiaoyaPalette.ink)
                                .lineLimit(2)
                            Spacer()
                            if let wids = ms.wordIds, !wids.isEmpty {
                                let isThreeOnly = ms.fourSkillsCount == 0 && ms.threeSkillsCount > 0
                                Button(isThreeOnly ? "补三会打卡" : "立即补默") {
                                    Task {
                                        await controller.startCatchUpSlot(
                                            wordIds: wids,
                                            title: ms.title,
                                            isThreeSkillsOnly: isThreeOnly
                                        )
                                    }
                                }
                                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: XiaoyaPalette.statusCoral, compact: true))
                            }
                            Button("移至今天") {
                                Task {
                                    await controller.mutateEnglishCalendar(
                                        EnglishCalendarMutateRequest(action: "reschedule_slot", toDay: data.today, slotId: ms.id),
                                        successMessage: "已将「\(ms.title)」移至今天"
                                    )
                                }
                            }
                            .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                        }
                    }
                }
                .padding(12)
                .background(XiaoyaPalette.statusCoral.opacity(0.07), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }

            if let act = day.actual {
                XiaoyaHairlineDivider()
                actualRecapSection(actual: act, title: "当日实绩回顾")
            } else if missedSlots.isEmpty {
                XiaoyaHairlineDivider()
                Text("当日无默写、听读认或专项训练记录。")
                    .font(XiaoyaType.rounded(XiaoyaType.subhead))
                    .foregroundStyle(XiaoyaPalette.tertiaryInk)
                    .padding(.vertical, 12)
            }
        }
    }

    private func actualRecapSection(actual: EnglishCalendarActualSummary, title: String) -> some View {
        let formalSessions = (actual.sessions ?? []).filter(\.isFormal)
        let trainSessions = (actual.sessions ?? []).filter { !$0.isFormal }
        let formalItems = actual.items ?? []
        let unitLabels = actual.unitLabels ?? []
        let slotTitles = actual.slotTitles ?? []

        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(title)
                    .font(XiaoyaType.rounded(XiaoyaType.cardTitle, weight: .semibold))
                    .foregroundStyle(XiaoyaPalette.ink)
                Spacer()
                if actual.sessionCount > 0 {
                    let accText = actual.accuracy.map { String(format: " · %.1f%%", $0) } ?? ""
                    Text("正式考核 \(actual.sessionCount) 场 · \(actual.totalCount) 词（对 \(actual.correctCount) / 错 \(actual.wrongCount)\(accText)）")
                        .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(XiaoyaAccentContrast(accent).onPaper)
                }
            }

            if !slotTitles.isEmpty || !unitLabels.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(slotTitles, id: \.self) { st in
                        Text("完成批次：\(XiaoyaTextSanitizer.clean(st))")
                            .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                            .foregroundStyle(XiaoyaAccentContrast(accent).onPaper)
                    }
                    if !unitLabels.isEmpty {
                        Text("涉及单元：\(unitLabels.map { XiaoyaTextSanitizer.clean($0) }.joined(separator: "、"))")
                            .font(XiaoyaType.rounded(XiaoyaType.caption))
                            .foregroundStyle(XiaoyaPalette.secondaryInk)
                    }
                }
            }

            if !formalSessions.isEmpty {
                VStack(spacing: 6) {
                    ForEach(formalSessions) { ss in
                        HStack(spacing: 8) {
                            Text(ss.time.isEmpty ? "--:--" : ss.time)
                                .font(XiaoyaType.mono(XiaoyaType.caption, weight: .semibold))
                                .foregroundStyle(XiaoyaPalette.secondaryInk)
                            Text(XiaoyaTextSanitizer.clean(ss.kindLabel))
                                .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                                .foregroundStyle(XiaoyaPalette.ink)
                            if let units = ss.unitLabels, !units.isEmpty {
                                Text(units.joined(separator: "、"))
                                    .font(XiaoyaType.rounded(XiaoyaType.floor))
                                    .foregroundStyle(XiaoyaPalette.tertiaryInk)
                                    .lineLimit(1)
                            }
                            Spacer()
                            let accText = ss.accuracy.map { String(format: " · %.0f%%", $0) } ?? ""
                            Text("对 \(ss.correctCount) / 错 \(ss.wrongCount)\(accText)")
                                .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .medium))
                                .monospacedDigit()
                                .foregroundStyle(ss.wrongCount > 0 ? XiaoyaPalette.statusCoral : XiaoyaAccentContrast(accent).onPaper)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(XiaoyaPalette.warmPaper, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                }
            }

            if !formalItems.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("当日实默词汇（\(formalItems.count) 词）")
                        .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 196), spacing: 8)], spacing: 8) {
                        ForEach(formalItems) { item in
                            HStack(spacing: 6) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.word)
                                        .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .semibold))
                                        .foregroundStyle(XiaoyaPalette.ink)
                                        .lineLimit(1)
                                    Text(XiaoyaTextSanitizer.clean(item.zhSummary.isEmpty ? item.unitLabel : item.zhSummary))
                                        .font(XiaoyaType.rounded(XiaoyaType.floor))
                                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                                        .lineLimit(1)
                                }
                                Spacer(minLength: 4)
                                Text(item.isWrong ? "错" : "对")
                                    .font(XiaoyaType.rounded(XiaoyaType.floor, weight: .bold))
                                    .foregroundStyle(item.isWrong ? XiaoyaPalette.statusCoral : XiaoyaAccentContrast(accent).onPaper)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background(
                                        (item.isWrong ? XiaoyaPalette.statusCoral : accent).opacity(0.12),
                                        in: Capsule()
                                    )
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(
                                item.isWrong ? XiaoyaPalette.statusCoral.opacity(0.06) : XiaoyaPalette.warmPaper,
                                in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .strokeBorder(item.isWrong ? XiaoyaPalette.statusCoral.opacity(0.35) : XiaoyaPalette.hairline, lineWidth: 1)
                            )
                        }
                    }
                }
            }

            if !trainSessions.isEmpty {
                let summaryText = trainSessions
                    .map { "\(XiaoyaTextSanitizer.clean($0.kindLabel)) \($0.correctCount)/\($0.totalCount)" }
                    .joined(separator: " · ")
                Text("另含专项训练 \(trainSessions.count) 场：\(summaryText)")
                    .font(XiaoyaType.rounded(XiaoyaType.caption))
                    .foregroundStyle(XiaoyaPalette.tertiaryInk)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func activeOrFutureDayInspector(data: EnglishCalendarResponse, day: EnglishCalendarDay) -> some View {
        let daySlots = day.slots ?? []
        let dayReviewPlans = day.reviewPlans ?? []
        return VStack(alignment: .leading, spacing: 14) {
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
                        if day.isSkippedDay {
                            Text("已跳过")
                                .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                                .foregroundStyle(XiaoyaPalette.statusAmber)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 2)
                                .background(XiaoyaPalette.statusAmber.opacity(0.13), in: Capsule())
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

                if day.isSkippedDay {
                    Button("恢复当日（取消跳过）") {
                        Task {
                            await controller.mutateEnglishCalendar(
                                EnglishCalendarMutateRequest(action: "unskip_day", day: day.day),
                                successMessage: "已无损恢复 \(day.day) 原定排期"
                            )
                        }
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, emphasized: true, compact: true))
                } else if !day.fourSkillsItems.isEmpty || !day.threeSkillsItems.isEmpty {
                    Button("顺延后续排期 +1 天") {
                        Task {
                            await controller.mutateEnglishCalendar(
                                EnglishCalendarMutateRequest(
                                    action: "shift_day",
                                    fromDay: day.day,
                                    deltaDays: 1,
                                    cascade: true,
                                    includeOverdue: day.isToday
                                ),
                                successMessage: "已将 \(day.day) 设为跳过并顺延后续排期 +1 天（可一键恢复）"
                            )
                        }
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                }
            }

            if day.isSkippedDay {
                HStack(spacing: 10) {
                    Image(systemName: "calendar.badge.clock")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(XiaoyaPalette.statusAmber)
                    Text("当日已设为跳过，原定新学与艾宾浩斯复习任务已平滑顺延至下一学习日（不撞车）。")
                        .font(XiaoyaType.rounded(XiaoyaType.caption))
                        .foregroundStyle(XiaoyaPalette.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    Button("撤销跳过") {
                        Task {
                            await controller.mutateEnglishCalendar(
                                EnglishCalendarMutateRequest(action: "unskip_day", day: day.day),
                                successMessage: "已无损恢复 \(day.day) 原定排期"
                            )
                        }
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: XiaoyaPalette.statusAmber, compact: true))
                }
                .padding(12)
                .background(XiaoyaPalette.statusAmber.opacity(0.09), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }

            if day.isToday, let act = day.actual {
                XiaoyaHairlineDivider()
                actualRecapSection(actual: act, title: "今日已完成战报")
            }

            let legacy = day.isToday ? controller.todayStudyActivities.filter { $0.usesLegacyPlanQueue } : []
            let calendarActivities = day.studyActivities ?? []
            let acts = calendarActivities + legacy.filter { plan in
                !calendarActivities.contains { $0.planId == plan.planId }
            }
            if !acts.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text(day.isToday ? "当日学习安排 · 同步作业塔" : "预计当日复习/学习轮次")
                        .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(acts) { act in
                                HStack(spacing: 6) {
                                    if act.isCompleted {
                                        Image(systemName: "checkmark.circle.fill")
                                            .font(XiaoyaType.rounded(XiaoyaType.floor, weight: .bold))
                                            .foregroundStyle(XiaoyaAccentContrast(accent).onPaper)
                                    }
                                    Text(act.isCompleted ? "\(act.title) · 已练\(act.totalCount)词" : "\(act.title) · 待练\(act.remainingCount)词")
                                        .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                                        .monospacedDigit()
                                        .foregroundStyle(act.isCompleted ? XiaoyaPalette.secondaryInk : XiaoyaPalette.ink)
                                    if day.isToday {
                                        Button(act.isCompleted ? "再练" : "开始") {
                                            Task { await controller.startStudyActivity(act) }
                                        }
                                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, emphasized: !act.isCompleted, compact: true))
                                    }
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(
                                    act.isCompleted ? accent.opacity(0.08) : XiaoyaPalette.warmPaper,
                                    in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .strokeBorder(act.isCompleted ? accent.opacity(0.35) : XiaoyaPalette.hairline, lineWidth: 1)
                                )
                            }
                        }
                    }
                }
            }

            if !daySlots.isEmpty || !dayReviewPlans.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(daySlots) { sl in
                        HStack(spacing: 6) {
                            Text(sl.status == "completed" ? "已完成批次" : "当日新学批次")
                                .font(XiaoyaType.rounded(XiaoyaType.floor, weight: .semibold))
                                .foregroundStyle(sl.status == "completed" ? XiaoyaAccentContrast(accent).onPaper : XiaoyaPalette.secondaryInk)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background((sl.status == "completed" ? accent : XiaoyaPalette.tertiaryInk).opacity(0.11), in: Capsule())
                            Text("\(XiaoyaTextSanitizer.clean(sl.title))（\(sl.wordCount) 词）")
                                .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .medium))
                                .foregroundStyle(XiaoyaPalette.ink)
                        }
                    }
                    ForEach(dayReviewPlans) { rp in
                        HStack(spacing: 6) {
                            Text("指定复习")
                                .font(XiaoyaType.rounded(XiaoyaType.floor, weight: .semibold))
                                .foregroundStyle(XiaoyaPalette.statusAmber)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(XiaoyaPalette.statusAmber.opacity(0.12), in: Capsule())
                            Text(XiaoyaTextSanitizer.clean(rp.title))
                                .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .medium))
                                .foregroundStyle(XiaoyaPalette.ink)
                        }
                    }
                }
            }

            XiaoyaHairlineDivider()

            // Track A: Four-Skills Dictation List
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("四会 · 当日词汇（\(day.fourSkillsItems.count) 词）")
                            .font(XiaoyaType.rounded(XiaoyaType.cardTitle, weight: .semibold))
                            .foregroundStyle(XiaoyaPalette.ink)
                        Text("纸默词配套三项选择题，单项复习和只默写另列")
                            .font(XiaoyaType.rounded(XiaoyaType.caption))
                            .foregroundStyle(XiaoyaPalette.secondaryInk)
                    }
                    Spacer()
                    if day.isToday {
                        let paper = acts.first { $0.isPaperDictation && !$0.isCompleted && $0.canLaunch }
                        Button {
                            if let paper { Task { await controller.startStudyActivity(paper) } }
                        } label: {
                            Label("开始纸上默写", systemImage: "pencil.and.outline")
                        }
                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, emphasized: true, compact: true))
                        .disabled(paper == nil)
                    } else {
                        Text("未来排期预览")
                            .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .medium))
                            .foregroundStyle(XiaoyaPalette.tertiaryInk)
                    }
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
                        Text("三会词单独练习选择题或认读，不考拼写")
                            .font(XiaoyaType.rounded(XiaoyaType.caption))
                            .foregroundStyle(XiaoyaPalette.secondaryInk)
                    }
                    Spacer()
                    if day.isToday {
                        let recognition = day.studyActivities?.first { $0.mode == "recognition" && !$0.isCompleted && !$0.launchWordIds.isEmpty }
                        Button {
                            if let recognition { Task { await controller.startStudyActivity(recognition) } }
                        } label: {
                            Label("开始听读认打卡", systemImage: "ear.and.waveform")
                        }
                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, emphasized: true, compact: true))
                        .disabled(recognition == nil)
                    } else {
                        Text("未来排期预览")
                            .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .medium))
                            .foregroundStyle(XiaoyaPalette.tertiaryInk)
                    }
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
                Text("已按每日上限透明顺延至次日：错词 \(day.deferredWrong.count) 词 · 复习 \(day.deferredReview.count) 词")
                    .font(XiaoyaType.rounded(XiaoyaType.caption))
                    .foregroundStyle(XiaoyaPalette.tertiaryInk)
            }
        }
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

struct EnglishBatchPlanSheet: View {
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

                Toggle("跳过已掌握 / 巩固中词", isOn: $skipMastered)
                    .toggleStyle(.checkbox)
            }

            if let preview {
                let skippedNote: String = {
                    var parts: [String] = []
                    if let m = preview.skippedMasteredCount, m > 0 { parts.append("已掌握 \(m)") }
                    if let s = preview.skippedStudiedCount, s > 0 { parts.append("巩固/错词中 \(s)") }
                    if let q = preview.skippedQueuedCount, q > 0 { parts.append("待默批次 \(q)") }
                    return parts.isEmpty ? "" : "（已自动跳过：\(parts.joined(separator: " · "))）"
                }()
                VStack(alignment: .leading, spacing: 6) {
                    Text("排期预览：共 \(preview.totalWords) 词，拆分为 \(preview.slotCount) 天\(skippedNote)")
                        .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .semibold))
                        .foregroundStyle(XiaoyaPalette.ink)
                    ScrollView(.vertical) {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(preview.slots.prefix(12)) { s in
                                HStack {
                                    Text(s.day)
                                        .font(XiaoyaType.mono(XiaoyaType.caption, weight: .semibold))
                                    Text("新学 \(s.totalCount) 词（四会 \(s.fourSkillsCount) · 三会 \(s.threeSkillsCount)）")
                                        .font(XiaoyaType.rounded(XiaoyaType.caption))
                                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                                    Spacer()
                                    Text(s.words.prefix(4).joined(separator: ", "))
                                        .font(XiaoyaType.rounded(XiaoyaType.caption))
                                        .foregroundStyle(XiaoyaPalette.tertiaryInk)
                                        .lineLimit(1)
                                }
                            }
                            if let revDays = preview.reviewSchedule?.filter({ $0.reviewCount > 0 }), !revDays.isEmpty {
                                XiaoyaHairlineDivider()
                                    .padding(.vertical, 4)
                                Text("自动生成后续复习计划（未来 35 天 · 共 \(revDays.count) 个复习日）")
                                    .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                                    .foregroundStyle(XiaoyaAccentContrast(accent).onPaper)
                                ForEach(revDays.prefix(14)) { rd in
                                    let modeDesc = rd.modes.map { "\($0.label) \($0.count)词" }.joined(separator: " · ")
                                    HStack {
                                        Text(rd.day)
                                            .font(XiaoyaType.mono(XiaoyaType.caption, weight: .semibold))
                                        Text(modeDesc)
                                            .font(XiaoyaType.rounded(XiaoyaType.caption))
                                            .foregroundStyle(XiaoyaPalette.secondaryInk)
                                            .lineLimit(1)
                                        Spacer()
                                    }
                                }
                            }
                        }
                    }
                    .frame(maxHeight: 190)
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

struct EnglishPinWordToDaySheet: View {
    @ObservedObject var controller: EnglishStudyController
    let accent: Color
    let targetDay: String
    @Environment(\.dismiss) private var dismiss

    @State private var searchText: String = ""

    @State private var entries: [EnglishCalendarWordPage.Entry] = []
    @State private var total = 0
    @State private var loading = false
    @State private var errorText: String?
    @State private var adding = false
    @State private var added: Set<String> = []
    @State private var pageRequest = 0
    @State private var loadedQuery: String?

    private func search(reset: Bool) async {
        if reset {
            entries = []
            total = 0
        }
        loading = true
        errorText = nil
        defer { if !Task.isCancelled { loading = false } }
        do {
            if reset && !searchText.isEmpty { try await Task.sleep(for: .milliseconds(250)) }
            let page = try await controller.searchCalendarWords(searchText, offset: entries.count)
            try Task.checkCancellation()
            loadedQuery = searchText
            entries.append(contentsOf: page.entries)
            total = page.total
        } catch {
            if !Task.isCancelled { errorText = error.localizedDescription }
        }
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

            TextField("输入英文或中文释义", text: $searchText)
                .textFieldStyle(.roundedBorder)

            Text("个人词库和可见词书 · \(entries.count) / \(total) 词 · 点加入后收录")
                .font(XiaoyaType.rounded(XiaoyaType.caption))
                .foregroundStyle(XiaoyaPalette.secondaryInk)

            ScrollView(.vertical) {
                LazyVStack(spacing: 0) {
                    ForEach(entries) { word in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(word.word)
                                    .font(XiaoyaType.rounded(XiaoyaType.body, weight: .semibold))
                                    .foregroundStyle(XiaoyaPalette.ink)
                                Text("\(word.zhSummary) · \(word.masteryLevel == "three_skills" ? "三会" : "四会") · \(word.source)")
                                    .font(XiaoyaType.rounded(XiaoyaType.caption))
                                    .foregroundStyle(XiaoyaPalette.secondaryInk)
                            }
                            Spacer()
                            Button(added.contains(word.normalizedWord) ? "已加入" : "加入") {
                                adding = true
                                Task {
                                    defer { adding = false }
                                    if await controller.pinCalendarWord(id: word.id, text: word.word, day: targetDay) {
                                        added.insert(word.normalizedWord)
                                    }
                                }
                            }
                            .disabled(adding || added.contains(word.normalizedWord))
                            .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                        }
                        .padding(.vertical, 7)
                        XiaoyaHairlineDivider()
                    }
                    if loading {
                        ProgressView().controlSize(.small).padding()
                    } else if let errorText {
                        Text(errorText)
                        Button("重新查询") { pageRequest += 1 }
                    } else if entries.isEmpty {
                        Text("没有匹配的词，可先用「随手查词」收录生词。").padding()
                    } else if entries.count < total {
                        Button("加载更多") { pageRequest += 1 }.padding(.vertical, 8)
                    }
                }
            }
            .task(id: pageRequest) { await search(reset: loadedQuery != searchText || entries.isEmpty) }
            .id(searchText)
            .frame(height: 280)
        }
        .padding(20)
        .frame(width: 460)
        .background(XiaoyaPalette.stagePaper)
    }
}
