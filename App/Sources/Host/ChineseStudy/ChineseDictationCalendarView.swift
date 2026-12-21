import AppKit
import SwiftUI
import XiaoyaCore
import XiaoyaPlatform

// MARK: - Transparent Dictation Plan Calendar (Compact Calendar + Spacious Grouped Inspector)

@MainActor
struct ChineseDictationCalendarView: View {
    @ObservedObject var controller: ChineseStudyController
    let accent: Color

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var selectedDayKey: String = ""
    @State private var showAlgorithmPopover: Bool = false

    private let ink = XiaoyaPalette.ink
    private let muted = XiaoyaPalette.secondaryInk
    private let paperBg = XiaoyaPalette.stagePaper
    private let coralRed = XiaoyaPalette.statusCoral
    private let warmAmber = XiaoyaPalette.statusAmber
    private var contrast: XiaoyaAccentContrast { XiaoyaAccentContrast(accent) }

    private let weekdayHeaders = ["一", "二", "三", "四", "五", "六", "日"]

    private var calendarData: PlatformDictationCalendarResponse? {
        controller.dictationCalendar
    }

    private var selectedDayData: PlatformDictationCalendarDay? {
        guard let days = calendarData?.days else { return nil }
        if !selectedDayKey.isEmpty, let match = days.first(where: { $0.day == selectedDayKey }) {
            return match
        }
        return days.first(where: \.isToday) ?? days.first
    }

    var body: some View {
        Group {
            if let data = calendarData {
                HStack(alignment: .top, spacing: 14) {
                    leftCalendarSidebar(data: data)
                        .frame(width: 368)
                        .frame(maxHeight: .infinity, alignment: .top)

                    dayInspectorColumn(data: data, day: selectedDayData)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else if controller.isLoadingCalendar {
                VStack(spacing: 10) {
                    ProgressView()
                        .controlSize(.regular)
                    Text("正在生成默写动态日历…")
                        .font(.system(size: 14.5, weight: .medium, design: .rounded))
                        .foregroundStyle(muted)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(XiaoyaPalette.cardSurface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(ink.opacity(0.08), lineWidth: 1))
            } else {
                VStack(spacing: 12) {
                    Image(systemName: "calendar.badge.clock")
                        .font(.system(size: 32, weight: .semibold))
                        .foregroundStyle(accent.opacity(0.75))
                    Text("连接家庭后台后即可查看全透明默写日历")
                        .font(.system(size: 15.5, weight: .bold, design: .rounded))
                        .foregroundStyle(ink)
                    Button {
                        Task { await controller.loadDictationCalendar() }
                    } label: {
                        Label("刷新日历", systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(XiaoyaPalette.cardSurface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(ink.opacity(0.08), lineWidth: 1))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onAppear {
            if selectedDayKey.isEmpty {
                selectedDayKey = controller.snapshot.day.rawValue
            }
            Task { await controller.loadDictationCalendar(startDay: controller.calendarStartDay) }
        }
        .onChange(of: controller.dictationCalendar?.today) { _, newToday in
            if selectedDayKey.isEmpty, let newToday {
                selectedDayKey = newToday
            }
        }
    }

    // MARK: - 1. Left Compact Calendar + Pool Summary Column

    private func leftCalendarSidebar(data: PlatformDictationCalendarResponse) -> some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 12) {
                compactCalendarCard(data: data)
                poolSummaryCard(ov: data.poolOverview)
            }
        }
    }

    private func compactCalendarCard(data: PlatformDictationCalendarResponse) -> some View {
        let weeks = stride(from: 0, to: data.days.count, by: 7).map { idx in
            Array(data.days[idx..<min(idx + 7, data.days.count)])
        }
        let rolloverWeekday = data.poolOverview.rulesSummary.weeklyRolloverWeekday

        return VStack(alignment: .leading, spacing: 10) {
            // Compact date range + nav header
            HStack(spacing: 6) {
                Text("\(shortMD(data.startDay)) – \(shortMD(data.endDay))")
                    .font(.system(size: 14, weight: .bold, design: .monospaced))
                    .foregroundStyle(ink)

                Spacer(minLength: 4)

                Button {
                    shiftCalendar(days: -14)
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 13, weight: .bold))
                }
                .buttonStyle(XiaoyaIconButtonStyle(size: 26, tint: muted, circular: false))
                .help("前两周")

                Button("今天") {
                    selectedDayKey = controller.snapshot.day.rawValue
                    controller.calendarStartDay = nil
                    Task { await controller.loadDictationCalendar(startDay: nil) }
                }
                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))

                Button {
                    shiftCalendar(days: 14)
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 13, weight: .bold))
                }
                .buttonStyle(XiaoyaIconButtonStyle(size: 26, tint: muted, circular: false))
                .help("后两周")

                Button {
                    Task { await controller.loadDictationCalendar(startDay: controller.calendarStartDay) }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 13, weight: .semibold))
                }
                .buttonStyle(XiaoyaIconButtonStyle(size: 26, tint: muted, circular: false))
                .disabled(controller.isLoadingCalendar)
                .help("重新计算动态日历")
            }

            // Weekday headers
            HStack(spacing: 4) {
                ForEach(Array(weekdayHeaders.enumerated()), id: \.offset) { idx, title in
                    let isRolloverCol = (idx + 1) == rolloverWeekday
                    Text(title)
                        .font(.system(size: 13, weight: isRolloverCol ? .bold : .semibold, design: .rounded))
                        .foregroundStyle(isRolloverCol ? accent : muted)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 2)
                }
            }

            // 4-Week Compact Grid
            VStack(spacing: 5) {
                ForEach(Array(weeks.enumerated()), id: \.offset) { _, week in
                    HStack(spacing: 4) {
                        ForEach(week) { day in
                            compactCalendarDayCell(day: day)
                        }
                    }
                }
            }

            XiaoyaHairlineDivider()

            // Minimal Legend Strip
            HStack(spacing: 10) {
                legendDot(color: accent, label: "新词")
                legendDot(color: coralRed, label: "错词")
                legendDot(color: warmAmber, label: "查字")
                legendDot(color: ink, label: "指定")
                Spacer(minLength: 4)
                if rolloverWeekday >= 1 && rolloverWeekday <= 7 {
                    Text("\(data.poolOverview.rulesSummary.weeklyRolloverLabel)回滚")
                        .font(.system(size: 13, weight: .medium, design: .rounded))
                        .foregroundStyle(accent)
                }
            }
        }
        .padding(12)
        .background(XiaoyaPalette.cardSurface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(ink.opacity(0.08), lineWidth: 1))
    }

    private func compactCalendarDayCell(day: PlatformDictationCalendarDay) -> some View {
        let isSelected = (selectedDayData?.day == day.day)
        let errorTotal = day.counts.errorReview + day.counts.weeklyRollover
        let hasDeferred = day.counts.deferredErrors > 0 || day.counts.deferredLookups > 0

        let bg: Color = {
            if isSelected { return accent.opacity(0.11) }
            if day.isToday { return accent.opacity(0.05) }
            if day.isWeeklyRolloverDay && !day.isPast { return paperBg }
            if day.isPast { return XiaoyaPalette.subtleSurface.opacity(0.45) }
            return XiaoyaPalette.cardSurface
        }()

        let border: Color = {
            if isSelected { return accent }
            if day.isToday { return accent.opacity(0.45) }
            return ink.opacity(day.isPast ? 0.05 : 0.08)
        }()

        return Button {
            withAnimation(XiaoyaMotion.resolve(XiaoyaMotion.micro, reduceMotion: reduceMotion)) {
                selectedDayKey = day.day
            }
        } label: {
            VStack(spacing: 3) {
                // Row 1: Date number (accent capsule highlight on Today)
                if day.isToday {
                    Text(dayCellDateLabel(day.day))
                        .font(.system(size: 13, weight: .bold, design: .monospaced))
                        .foregroundStyle(contrast.onFill)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                        .background(accent, in: Capsule())
                } else {
                    Text(dayCellDateLabel(day.day))
                        .font(.system(size: 13.5, weight: isSelected ? .heavy : .semibold, design: .monospaced))
                        .foregroundStyle(isSelected ? accent : (day.isPast ? muted : ink))
                        .frame(height: 19)
                }

                // Row 2: Essential status (past checkmark OR planned total count)
                Group {
                    if day.isPast {
                        if let act = day.actual {
                            Image(systemName: act.wrongCount == 0 ? "checkmark.circle.fill" : "circle.inset.filled")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(act.wrongCount == 0 ? accent : warmAmber)
                        } else {
                            Color.clear
                        }
                    } else if day.counts.total > 0 {
                        Text("\(day.counts.total)")
                            .font(.system(size: 13, weight: .semibold, design: .monospaced))
                            .foregroundStyle(isSelected ? accent : muted)
                            .monospacedDigit()
                    } else if hasDeferred {
                        Image(systemName: "clock")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(muted)
                    } else {
                        Color.clear
                    }
                }
                .frame(height: 16)

                // Row 3: Source indicator dots (only for today & future planned days)
                HStack(spacing: 3) {
                    if !day.isPast && day.counts.total > 0 {
                        if day.counts.pinned > 0 {
                            Circle().fill(ink).frame(width: 5, height: 5)
                        }
                        if day.counts.lesson > 0 {
                            Circle().fill(accent).frame(width: 5, height: 5)
                        }
                        if errorTotal > 0 {
                            Circle().fill(coralRed).frame(width: 5, height: 5)
                        }
                        if day.counts.lookupIntake > 0 {
                            Circle().fill(warmAmber).frame(width: 5, height: 5)
                        }
                    }
                }
                .frame(height: 6)
            }
            .padding(.vertical, 6)
            .padding(.horizontal, 2)
            .frame(maxWidth: .infinity, minHeight: 56)
            .background(bg, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(border, lineWidth: isSelected ? 1.6 : 1)
            )
        }
        .buttonStyle(.plain)
        .xiaoyaPointerHover()
    }

    private func poolSummaryCard(ov: PlatformDictationCalendarPoolOverview) -> some View {
        let rs = ov.rulesSummary
        let chain = rs.ebbinghausIntervalsDays.map { "+\($0)" }.joined(separator: "/")

        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                compactPoolMetric(
                    label: "待回滚错词",
                    value: "\(ov.totalActiveErrors)",
                    unit: "词",
                    detail: ov.deferredErrorsToday > 0
                        ? "今日 \(ov.dueErrorsToday) · 顺延 \(ov.deferredErrorsToday)"
                        : "今日安排 \(ov.dueErrorsToday)",
                    tint: ov.totalActiveErrors > 0 ? coralRed : accent
                )

                XiaoyaHairlineDivider(vertical: true, inset: 2)
                    .frame(height: 36)

                compactPoolMetric(
                    label: "查字 / 手录",
                    value: "\(ov.totalLookupBacklog)",
                    unit: "词",
                    detail: ov.deferredLookupsToday > 0
                        ? "今日 \(ov.dueLookupsToday) · 排队 \(ov.deferredLookupsToday)"
                        : "今日带入 \(ov.dueLookupsToday)",
                    tint: warmAmber
                )
            }

            XiaoyaHairlineDivider()

            VStack(alignment: .leading, spacing: 3) {
                Text("排期规则 · \(rs.totalRounds)轮（\(chain)天）")
                    .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(ink)
                Text("错词≤\(rs.dailyReviewLimit) 词/天 · 查字≤\(rs.dailyLookupLimit) 词/天 · \(rs.weeklyRolloverLabel)大回滚")
                    .font(.system(size: 13))
                    .foregroundStyle(muted)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack(spacing: 8) {
                Button {
                    showAlgorithmPopover.toggle()
                } label: {
                    Label("算法说明", systemImage: "info.circle")
                }
                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, emphasized: showAlgorithmPopover, compact: true))
                .popover(isPresented: $showAlgorithmPopover, arrowEdge: .trailing) {
                    algorithmExplanationPopover(ov: ov)
                }

                Spacer(minLength: 4)

                Button {
                    controller.unlockParentWordManager {
                        controller.screen = .wordBank
                    }
                } label: {
                    Label("词库挑词", systemImage: "slider.horizontal.3")
                }
                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
            }
        }
        .padding(14)
        .background(XiaoyaPalette.cardSurface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(ink.opacity(0.08), lineWidth: 1))
    }

    private func compactPoolMetric(label: String, value: String, unit: String, detail: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 5) {
                Circle().fill(tint).frame(width: 7, height: 7)
                Text(label)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(muted)
            }
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value)
                    .font(.system(size: 19, weight: .bold, design: .rounded))
                    .foregroundStyle(ink)
                    .monospacedDigit()
                Text(unit)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(muted)
            }
            Text(detail)
                .font(.system(size: 13))
                .foregroundStyle(muted)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func legendDot(color: Color, label: String) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(label)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(muted)
        }
    }

    private func algorithmExplanationPopover(ov: PlatformDictationCalendarPoolOverview?) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "doc.text.magnifyingglass")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(accent)
                Text("默写滚动算法公开说明书")
                    .font(.system(size: 16, weight: .bold, design: .rounded))
                    .foregroundStyle(ink)
            }

            XiaoyaHairlineDivider()

            let notes = ov?.algorithmNotes ?? [
                "默错回滚曲线：写错后按 +1天 → +3天 → +7天 → 掌握；中途再错重置回第 1 轮。",
                "查字快速轮转：今天在「问生字」查的新字次日滚入默写，首次写对即掌握，写错转入默错曲线。",
                "每周集中回滚：周日无新课日清仓到期错词并复查本周未毕业错词，查字配额翻倍。",
            ]
            ForEach(Array(notes.enumerated()), id: \.offset) { idx, line in
                HStack(alignment: .top, spacing: 8) {
                    Text("\(idx + 1).")
                        .font(.system(size: 13.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(accent)
                        .frame(width: 18, alignment: .trailing)
                    Text(line)
                        .font(.system(size: 13.5, weight: .regular))
                        .foregroundStyle(ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            XiaoyaHairlineDivider()

            Text("注：未来日期为基于当前词库的确定性动态推演；今天交卷产生的新错词或新查生字会自动实时滚入明天及后续轮次。")
                .font(.system(size: 13))
                .foregroundStyle(muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(18)
        .frame(width: 460)
        .background(XiaoyaPalette.cardSurface)
    }

    // MARK: - 2. Right Spacious Grouped Inspector

    private func dayInspectorColumn(data: PlatformDictationCalendarResponse, day: PlatformDictationCalendarDay?) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if let day {
                dayInspectorHeader(day: day)
                XiaoyaHairlineDivider()

                ScrollView(.vertical, showsIndicators: true) {
                    VStack(alignment: .leading, spacing: 20) {
                        if day.isPast {
                            pastDayInspectorSection(day: day)
                        } else {
                            plannedDayInspectorSection(day: day)
                        }
                    }
                    .padding(.vertical, 2)
                    .padding(.trailing, 6)
                }
            }
        }
        .padding(18)
        .background(XiaoyaPalette.cardSurface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(ink.opacity(0.08), lineWidth: 1))
    }

    @ViewBuilder
    private func dayInspectorHeader(day: PlatformDictationCalendarDay) -> some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Text(day.day)
                        .font(.system(size: 19, weight: .bold, design: .monospaced))
                        .foregroundStyle(ink)
                    Text("周\(weekdayHeaders[max(0, min(6, day.weekday - 1))])")
                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                        .foregroundStyle(muted)

                    if day.isToday {
                        inspectorTag("今日", tint: accent)
                    } else if day.isPast {
                        inspectorTag("历史实绩", tint: muted)
                    } else {
                        inspectorTag("排期推演", tint: accent)
                    }

                    if day.isWeeklyRolloverDay && !day.isPast {
                        inspectorTag("每周回滚日", tint: coralRed)
                    }
                }

                // Non-zero breakdown strip (hide 0-count noise)
                if !day.isPast {
                    plannedSummaryStrip(counts: day.counts)
                } else if let act = day.actual {
                    HStack(spacing: 10) {
                        Text("共默 \(act.totalCount) 题")
                            .font(.system(size: 13.5, weight: .bold, design: .rounded))
                            .foregroundStyle(ink)
                            .monospacedDigit()
                        summaryChip(dot: accent, text: "写对 \(act.correctCount)")
                        if act.wrongCount > 0 {
                            summaryChip(dot: coralRed, text: "写错 \(act.wrongCount)")
                        }
                        if let acc = act.accuracy {
                            Text("正确率 \(Int((acc * 100).rounded()))%")
                                .font(.system(size: 13.5, weight: .medium, design: .rounded))
                                .foregroundStyle(muted)
                                .monospacedDigit()
                        }
                        if act.sessionCount > 1 {
                            Text("(\(act.sessionCount) 场)")
                                .font(.system(size: 13))
                                .foregroundStyle(muted)
                        }
                    }
                } else {
                    Text("当天无默写记录")
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(muted)
                }
            }

            Spacer(minLength: 8)

            if day.isToday && day.counts.total > 0 {
                Button {
                    controller.startDictation()
                } label: {
                    Label("开始默写", systemImage: "play.fill")
                }
                .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent, compact: true))
            }
        }
    }

    @ViewBuilder
    private func plannedSummaryStrip(counts: PlatformDictationCalendarDayCounts) -> some View {
        let errCount = counts.errorReview + counts.weeklyRollover
        if counts.total > 0 {
            HStack(spacing: 12) {
                Text("共 \(counts.total) 题")
                    .font(.system(size: 13.5, weight: .bold, design: .rounded))
                    .foregroundStyle(ink)
                    .monospacedDigit()

                if counts.pinned > 0 {
                    summaryChip(dot: ink, text: "指定 \(counts.pinned)")
                }
                if counts.lesson > 0 {
                    summaryChip(dot: accent, text: "新词 \(counts.lesson)")
                }
                if errCount > 0 {
                    summaryChip(dot: coralRed, text: "错词 \(errCount)")
                }
                if counts.lookupIntake > 0 {
                    summaryChip(dot: warmAmber, text: "查字 \(counts.lookupIntake)")
                }
            }
        } else {
            Text("当天暂无默写安排")
                .font(.system(size: 13.5, weight: .medium))
                .foregroundStyle(muted)
        }
    }

    private func summaryChip(dot: Color, text: String) -> some View {
        HStack(spacing: 5) {
            Circle().fill(dot).frame(width: 6.5, height: 6.5)
            Text(text)
                .font(.system(size: 13.5, weight: .medium, design: .rounded))
                .foregroundStyle(muted)
                .monospacedDigit()
        }
    }

    // MARK: - 2A. Past Day Grouped Results

    @ViewBuilder
    private func pastDayInspectorSection(day: PlatformDictationCalendarDay) -> some View {
        if let act = day.actual, !act.items.isEmpty {
            let wrongItems = act.items.filter(\.isWrong)
            let correctItems = act.items.filter { !$0.isWrong }

            if !wrongItems.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    groupHeader(
                        title: "写错待巩固",
                        count: wrongItems.count,
                        icon: "xmark.circle.fill",
                        tint: coralRed,
                        trailingHint: "已自动进入回滚曲线"
                    )
                    VStack(spacing: 0) {
                        ForEach(Array(wrongItems.enumerated()), id: \.element.id) { idx, item in
                            HStack(spacing: 10) {
                                Text(XiaoyaTextSanitizer.clean(item.text))
                                    .font(.custom("STKaiti", size: item.isExercise ? 16 : 19).weight(.bold))
                                    .foregroundStyle(ink)
                                    .lineLimit(item.isExercise ? 2 : 1)
                                Spacer(minLength: 8)
                                if let nxt = item.nextReviewDay {
                                    Text("下次 \(shortMD(nxt))")
                                        .font(.system(size: 13, weight: .semibold, design: .monospaced))
                                        .foregroundStyle(coralRed)
                                }
                            }
                            .padding(.vertical, 7)
                            if idx < wrongItems.count - 1 {
                                XiaoyaHairlineDivider()
                            }
                        }
                    }
                }
            }

            if !correctItems.isEmpty {
                let words = correctItems.filter { !$0.isExercise }
                let exercises = correctItems.filter(\.isExercise)
                let allMastered = correctItems.allSatisfy { $0.nextReviewDay == nil }

                VStack(alignment: .leading, spacing: 10) {
                    groupHeader(
                        title: "写对掌握",
                        count: correctItems.count,
                        icon: "checkmark.circle.fill",
                        tint: accent,
                        trailingHint: allMastered ? "全部已掌握" : nil
                    )

                    if !words.isEmpty {
                        let cols = [GridItem(.adaptive(minimum: 155, maximum: 220), spacing: 12, alignment: .leading)]
                        LazyVGrid(columns: cols, alignment: .leading, spacing: 10) {
                            ForEach(words) { item in
                                HStack(alignment: .firstTextBaseline, spacing: 6) {
                                    Text(XiaoyaTextSanitizer.clean(item.text))
                                        .font(.custom("STKaiti", size: 19).weight(.bold))
                                        .foregroundStyle(ink)
                                        .lineLimit(1)
                                    if let nxt = item.nextReviewDay {
                                        Text("复测 \(shortMD(nxt))")
                                            .font(.system(size: 13, weight: .medium, design: .monospaced))
                                            .foregroundStyle(muted)
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.vertical, 4)
                            }
                        }
                    }

                    if !exercises.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(exercises) { item in
                                HStack(spacing: 8) {
                                    Text(XiaoyaTextSanitizer.clean(item.text))
                                        .font(.system(size: 14.5, weight: .medium))
                                        .foregroundStyle(ink)
                                    Spacer(minLength: 8)
                                    if let nxt = item.nextReviewDay {
                                        Text("复测 \(shortMD(nxt))")
                                            .font(.system(size: 13, weight: .medium, design: .monospaced))
                                            .foregroundStyle(muted)
                                    }
                                }
                                .padding(.vertical, 4)
                            }
                        }
                    }
                }
            }
        } else {
            emptyInspectorState(
                icon: "calendar",
                title: "当天无默写记录",
                subtitle: "选择其他日期查看历史实绩或未来排期"
            )
        }
    }

    // MARK: - 2B. Planned Day Grouped Sections (Zero Repetition)

    @ViewBuilder
    private func plannedDayInspectorSection(day: PlatformDictationCalendarDay) -> some View {
        if !day.buckets.pinned.isEmpty {
            pinnedGroupSection(entries: day.buckets.pinned, targetDay: day.day)
        }

        if !day.buckets.errorReview.isEmpty {
            errorCurveGroupSection(
                title: "默错回滚",
                icon: "arrow.counterclockwise.circle.fill",
                entries: day.buckets.errorReview,
                targetDay: day.day
            )
        }

        if !day.buckets.weeklyRollover.isEmpty {
            errorCurveGroupSection(
                title: "每周集中回滚",
                icon: "arrow.triangle.2.circlepath",
                entries: day.buckets.weeklyRollover,
                targetDay: day.day
            )
        }

        if !day.buckets.lookupIntake.isEmpty {
            lookupIntakeGroupSection(entries: day.buckets.lookupIntake, targetDay: day.day)
        }

        if !day.buckets.lesson.isEmpty {
            lessonGroupSection(entries: day.buckets.lesson, lessons: day.lessons, targetDay: day.day)
        }

        if !day.deferredErrors.isEmpty || !day.deferredLookups.isEmpty {
            deferredOverflowSection(errors: day.deferredErrors, lookups: day.deferredLookups)
        }

        if day.counts.total == 0 {
            emptyInspectorState(
                icon: day.isWeeklyRolloverDay ? "checkmark.seal" : "calendar.badge.checkmark",
                title: day.isWeeklyRolloverDay ? "本周暂无待回滚错词" : "当天暂无默写安排",
                subtitle: "如有新错词或查字生词，系统将自动滚动排入"
            )
        }
    }

    // MARK: Group 1: Pinned Words

    private func pinnedGroupSection(entries: [PlatformDictationCalendarEntry], targetDay: String) -> some View {
        let words = entries.filter { !$0.isExercise }
        let exercises = entries.filter(\.isExercise)

        return VStack(alignment: .leading, spacing: 10) {
            groupHeader(
                title: "家长指定必默",
                count: entries.count,
                icon: "pin.fill",
                tint: ink,
                trailingHint: nil
            )

            if !words.isEmpty {
                let cols = [GridItem(.adaptive(minimum: 185, maximum: 260), spacing: 14, alignment: .leading)]
                LazyVGrid(columns: cols, alignment: .leading, spacing: 10) {
                    ForEach(words) { entry in
                        HStack(alignment: .center, spacing: 6) {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(alignment: .firstTextBaseline, spacing: 6) {
                                    Text(XiaoyaTextSanitizer.clean(entry.text))
                                        .font(.custom("STKaiti", size: 19.5).weight(.bold))
                                        .foregroundStyle(ink)
                                        .lineLimit(1)
                                    if !entry.pinyin.isEmpty {
                                        Text(XiaoyaTextSanitizer.clean(entry.pinyin))
                                            .font(.system(size: 13, weight: .medium, design: .rounded))
                                            .foregroundStyle(muted)
                                            .lineLimit(1)
                                    }
                                }
                                if let meta = pinnedShortMeta(entry: entry, targetDay: targetDay) {
                                    Text(meta)
                                        .font(.system(size: 13))
                                        .foregroundStyle(muted)
                                        .lineLimit(1)
                                }
                            }
                            Spacer(minLength: 4)
                            parentActionButton(entry: entry, targetDay: targetDay)
                        }
                        .padding(.vertical, 4)
                    }
                }
            }

            if !exercises.isEmpty {
                VStack(spacing: 0) {
                    ForEach(Array(exercises.enumerated()), id: \.element.id) { idx, entry in
                        HStack(spacing: 8) {
                            Text(XiaoyaTextSanitizer.clean(entry.text))
                                .font(.system(size: 14.5, weight: .medium))
                                .foregroundStyle(ink)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 6)
                            parentActionButton(entry: entry, targetDay: targetDay)
                        }
                        .padding(.vertical, 6)
                        if idx < exercises.count - 1 {
                            XiaoyaHairlineDivider()
                        }
                    }
                }
            }
        }
    }

    // MARK: Group 2 & 3: Error Review & Weekly Rollover (Structured Single-Line Rows)

    private func errorCurveGroupSection(
        title: String,
        icon: String,
        entries: [PlatformDictationCalendarEntry],
        targetDay: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            groupHeader(
                title: title,
                count: entries.count,
                icon: icon,
                tint: coralRed,
                trailingHint: nil
            )

            VStack(spacing: 0) {
                ForEach(Array(entries.enumerated()), id: \.element.id) { idx, entry in
                    HStack(alignment: .center, spacing: 10) {
                        // Word + Pinyin
                        HStack(alignment: .firstTextBaseline, spacing: 7) {
                            Text(XiaoyaTextSanitizer.clean(entry.text))
                                .font(
                                    entry.isExercise
                                        ? .system(size: 15, weight: .semibold, design: .rounded)
                                        : .custom("STKaiti", size: 19.5).weight(.bold)
                                )
                                .foregroundStyle(ink)
                                .lineLimit(entry.isExercise ? 2 : 1)
                            if !entry.pinyin.isEmpty && !entry.isExercise {
                                Text(XiaoyaTextSanitizer.clean(entry.pinyin))
                                    .font(.system(size: 13, weight: .medium, design: .rounded))
                                    .foregroundStyle(muted)
                                    .lineLimit(1)
                            }
                        }

                        Spacer(minLength: 8)

                        // Structured stage + overdue metadata
                        HStack(spacing: 8) {
                            Text(errorStageLabel(entry))
                                .font(.system(size: 13, weight: .medium, design: .rounded))
                                .foregroundStyle(muted)
                                .monospacedDigit()

                            if entry.overdueDays > 0 {
                                Text("逾期\(entry.overdueDays)天")
                                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                                    .foregroundStyle(coralRed)
                                    .monospacedDigit()
                            }

                            Text(shortNextOutcome(entry))
                                .font(.system(size: 13, weight: .semibold, design: .monospaced))
                                .foregroundStyle(entry.nextIfCorrectDay == nil ? accent : muted)
                                .frame(minWidth: 68, alignment: .trailing)

                            parentActionButton(entry: entry, targetDay: targetDay)
                        }
                    }
                    .padding(.vertical, 7)

                    if idx < entries.count - 1 {
                        XiaoyaHairlineDivider()
                    }
                }
            }
        }
    }

    // MARK: Group 4: Lookup / Manual Intake (Compact Multi-Column Grid)

    private func lookupIntakeGroupSection(entries: [PlatformDictationCalendarEntry], targetDay: String) -> some View {
        let cols = [GridItem(.adaptive(minimum: 200, maximum: 280), spacing: 14, alignment: .leading)]

        return VStack(alignment: .leading, spacing: 10) {
            groupHeader(
                title: "查字 / 手录",
                count: entries.count,
                icon: "character.magnifyingglass",
                tint: warmAmber,
                trailingHint: "首测写对即掌握"
            )

            LazyVGrid(columns: cols, alignment: .leading, spacing: 10) {
                ForEach(entries) { entry in
                    HStack(alignment: .center, spacing: 6) {
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(XiaoyaTextSanitizer.clean(entry.text))
                                .font(.custom("STKaiti", size: 19.5).weight(.bold))
                                .foregroundStyle(ink)
                                .lineLimit(1)
                            if !entry.pinyin.isEmpty {
                                Text(XiaoyaTextSanitizer.clean(entry.pinyin))
                                    .font(.system(size: 13, weight: .medium, design: .rounded))
                                    .foregroundStyle(muted)
                                    .lineLimit(1)
                            }
                        }

                        Spacer(minLength: 4)

                        Text(shortLookupSourceLabel(entry))
                            .font(.system(size: 13, weight: .medium, design: .rounded))
                            .foregroundStyle(warmAmber)
                            .lineLimit(1)

                        parentActionButton(entry: entry, targetDay: targetDay)
                    }
                    .padding(.vertical, 4)
                }
            }
        }
    }

    // MARK: Group 5: Textbook Lessons (Grouped by Lesson -> Clean Word Grid + Exercises)

    private struct LessonSubgroup: Identifiable {
        let id: String
        let title: String
        let words: [PlatformDictationCalendarEntry]
        let exercises: [PlatformDictationCalendarEntry]
        var totalCount: Int { words.count + exercises.count }
    }

    private func lessonGroupSection(
        entries: [PlatformDictationCalendarEntry],
        lessons: [PlatformDictationCalendarLessonRef],
        targetDay: String
    ) -> some View {
        let subgroups = buildLessonSubgroups(entries: entries, lessons: lessons)
        let allFirstTryMaster = entries.allSatisfy { $0.nextIfCorrectDay == nil }

        return VStack(alignment: .leading, spacing: 12) {
            groupHeader(
                title: "课本新词",
                count: entries.count,
                icon: "book.closed.fill",
                tint: accent,
                trailingHint: allFirstTryMaster ? "首测写对即掌握" : nil
            )

            ForEach(Array(subgroups.enumerated()), id: \.element.id) { idx, group in
                VStack(alignment: .leading, spacing: 10) {
                    if !group.title.isEmpty {
                        HStack(spacing: 6) {
                            Text(group.title)
                                .font(.system(size: 14, weight: .semibold, design: .rounded))
                                .foregroundStyle(ink)
                            if subgroups.count > 1 {
                                Text("· \(group.totalCount) 题")
                                    .font(.system(size: 13, weight: .medium, design: .rounded))
                                    .foregroundStyle(muted)
                            }
                        }
                    }

                    if !group.words.isEmpty {
                        let cols = [GridItem(.adaptive(minimum: 175, maximum: 240), spacing: 14, alignment: .leading)]
                        LazyVGrid(columns: cols, alignment: .leading, spacing: 10) {
                            ForEach(group.words) { entry in
                                HStack(alignment: .center, spacing: 6) {
                                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                                        Text(XiaoyaTextSanitizer.clean(entry.text))
                                            .font(.custom("STKaiti", size: 19.5).weight(.bold))
                                            .foregroundStyle(ink)
                                            .lineLimit(1)
                                        if !entry.pinyin.isEmpty {
                                            Text(XiaoyaTextSanitizer.clean(entry.pinyin))
                                                .font(.system(size: 13, weight: .medium, design: .rounded))
                                                .foregroundStyle(muted)
                                                .lineLimit(1)
                                        }
                                        if entry.isSupplement {
                                            Text("补")
                                                .font(.system(size: 13, weight: .semibold, design: .rounded))
                                                .foregroundStyle(accent)
                                        }
                                    }

                                    Spacer(minLength: 4)

                                    if let nxt = entry.nextIfCorrectDay {
                                        Text("对→\(shortMD(nxt))")
                                            .font(.system(size: 13, weight: .medium, design: .monospaced))
                                            .foregroundStyle(muted)
                                    }

                                    parentActionButton(entry: entry, targetDay: targetDay)
                                }
                                .padding(.vertical, 4)
                            }
                        }
                    }

                    if !group.exercises.isEmpty {
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(Array(group.exercises.enumerated()), id: \.element.id) { exIdx, entry in
                                HStack(alignment: .center, spacing: 8) {
                                    if let kind = exerciseKindBadge(entry.reason) {
                                        Text(kind)
                                            .font(.system(size: 13, weight: .semibold, design: .rounded))
                                            .foregroundStyle(accent)
                                            .padding(.horizontal, 7)
                                            .padding(.vertical, 1)
                                            .background(accent.opacity(0.09), in: Capsule())
                                    }
                                    Text(XiaoyaTextSanitizer.clean(entry.text))
                                        .font(.system(size: 14.5, weight: .medium))
                                        .foregroundStyle(ink)
                                        .fixedSize(horizontal: false, vertical: true)
                                    Spacer(minLength: 6)
                                    parentActionButton(entry: entry, targetDay: targetDay)
                                }
                                .padding(.vertical, 6)
                                if exIdx < group.exercises.count - 1 {
                                    XiaoyaHairlineDivider()
                                }
                            }
                        }
                    }
                }

                if idx < subgroups.count - 1 {
                    XiaoyaHairlineDivider()
                }
            }
        }
    }

    private func buildLessonSubgroups(
        entries: [PlatformDictationCalendarEntry],
        lessons: [PlatformDictationCalendarLessonRef]
    ) -> [LessonSubgroup] {
        let lessonById = Dictionary(uniqueKeysWithValues: lessons.map { ($0.id, $0) })
        var orderedKeys: [String] = []
        var grouped: [String: [PlatformDictationCalendarEntry]] = [:]

        for entry in entries {
            let key: String
            if let lid = entry.lessonId, !lid.isEmpty {
                key = lid
            } else if !entry.lessonTag.isEmpty {
                key = "tag:\(entry.lessonTag)"
            } else {
                key = "other"
            }
            if grouped[key] == nil {
                orderedKeys.append(key)
            }
            grouped[key, default: []].append(entry)
        }

        return orderedKeys.map { key in
            let list = grouped[key] ?? []
            let title: String
            if let ref = lessonById[key] {
                let cleanTitle = XiaoyaTextSanitizer.clean(ref.title)
                title = cleanTitle.isEmpty ? "第 \(ref.lessonNo) 课" : "第 \(ref.lessonNo) 课《\(cleanTitle)》"
            } else if key.hasPrefix("tag:") {
                title = XiaoyaTextSanitizer.clean(String(key.dropFirst(4)))
            } else if let firstReason = list.first?.reason {
                let raw = firstReason.components(separatedBy: " · ").first ?? ""
                title = XiaoyaTextSanitizer.clean(raw)
            } else {
                title = ""
            }
            return LessonSubgroup(
                id: key,
                title: title,
                words: list.filter { !$0.isExercise },
                exercises: list.filter(\.isExercise)
            )
        }
    }

    // MARK: Group 6: Deferred Overflow

    private func deferredOverflowSection(
        errors: [PlatformDictationCalendarEntry],
        lookups: [PlatformDictationCalendarEntry]
    ) -> some View {
        let errNames = errors.prefix(15).map { XiaoyaTextSanitizer.clean($0.text) }.joined(separator: "、")
        let lkpNames = lookups.prefix(15).map { XiaoyaTextSanitizer.clean($0.text) }.joined(separator: "、")

        return VStack(alignment: .leading, spacing: 8) {
            groupHeader(
                title: "超出当日配额 · 顺延次日",
                count: errors.count + lookups.count,
                icon: "clock.arrow.circlepath",
                tint: muted,
                trailingHint: nil
            )
            if !errors.isEmpty {
                Text("错词（\(errors.count)）：\(errNames)\(errors.count > 15 ? "…" : "")")
                    .font(.system(size: 13.5))
                    .foregroundStyle(coralRed.opacity(0.9))
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !lookups.isEmpty {
                Text("查字（\(lookups.count)）：\(lkpNames)\(lookups.count > 15 ? "…" : "")")
                    .font(.system(size: 13.5))
                    .foregroundStyle(muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: Shared Subcomponents

    private func groupHeader(
        title: String,
        count: Int,
        icon: String,
        tint: Color,
        trailingHint: String?
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 13.5, weight: .bold))
                    .foregroundStyle(tint)
                Text(title)
                    .font(.system(size: 14.5, weight: .bold, design: .rounded))
                    .foregroundStyle(tint)
                Text("\(count)")
                    .font(.system(size: 13, weight: .bold, design: .monospaced))
                    .foregroundStyle(tint)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 1)
                    .background(tint.opacity(0.10), in: Capsule())

                Spacer(minLength: 8)

                if let hint = trailingHint, !hint.isEmpty {
                    Text(hint)
                        .font(.system(size: 13, weight: .medium, design: .rounded))
                        .foregroundStyle(muted)
                }
            }
            XiaoyaHairlineDivider()
        }
    }

    @ViewBuilder
    private func parentActionButton(entry: PlatformDictationCalendarEntry, targetDay: String) -> some View {
        if controller.isParentWordManagerUnlocked, let wid = entry.wordId {
            if entry.bucket == "pinned" {
                Button {
                    Task {
                        _ = await controller.parentUpdateWord(
                            wordId: wid,
                            patch: PlatformChineseStudyWordPatchRequest(action: "unpin_today"),
                            successMessage: "已将「\(XiaoyaTextSanitizer.clean(entry.text))」移出必默"
                        )
                    }
                } label: {
                    Image(systemName: "pin.slash")
                        .font(.system(size: 13, weight: .semibold))
                }
                .buttonStyle(XiaoyaIconButtonStyle(size: 24, tint: muted, circular: true))
                .help("移出今日必默")
            } else if targetDay == controller.snapshot.day.rawValue {
                Button {
                    Task {
                        _ = await controller.parentUpdateWord(
                            wordId: wid,
                            patch: PlatformChineseStudyWordPatchRequest(action: "postpone", day: targetDay),
                            successMessage: "已将「\(XiaoyaTextSanitizer.clean(entry.text))」推迟到明天"
                        )
                    }
                } label: {
                    Image(systemName: "arrow.forward.circle")
                        .font(.system(size: 13, weight: .semibold))
                }
                .buttonStyle(XiaoyaIconButtonStyle(size: 24, tint: muted, circular: true))
                .help("推迟到明天")
            }
        }
    }

    private func inspectorTag(_ text: String, tint: Color) -> some View {
        Text(text)
            .font(.system(size: 13, weight: .semibold, design: .rounded))
            .foregroundStyle(tint)
            .padding(.horizontal, 8)
            .padding(.vertical, 2)
            .background(tint.opacity(0.10), in: Capsule())
    }

    private func emptyInspectorState(icon: String, title: String, subtitle: String) -> some View {
        VStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 26, weight: .medium))
                .foregroundStyle(muted.opacity(0.65))
            Text(title)
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .foregroundStyle(ink)
            Text(subtitle)
                .font(.system(size: 13))
                .foregroundStyle(muted)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 56)
    }

    // MARK: - Formatting Helpers

    private func pinnedShortMeta(entry: PlatformDictationCalendarEntry, targetDay: String) -> String? {
        var parts: [String] = []
        if let pd = entry.pinnedDay, pd < targetDay {
            parts.append("原定 \(shortMD(pd))")
        }
        if entry.wrongCount > 0 {
            parts.append("错 \(entry.wrongCount) 次")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private func errorStageLabel(_ entry: PlatformDictationCalendarEntry) -> String {
        let total = max(1, entry.totalStages)
        let round = min(entry.srsStage + 1, total)
        if entry.wrongCount > 0 {
            return "错\(entry.wrongCount)次 · \(round)/\(total)轮"
        }
        return "巩固 · \(round)/\(total)轮"
    }

    private func shortNextOutcome(_ entry: PlatformDictationCalendarEntry) -> String {
        if let nxt = entry.nextIfCorrectDay {
            return "对→\(shortMD(nxt))"
        }
        if entry.status == "mastered" {
            return "已掌握"
        }
        return "写对毕业"
    }

    private func shortLookupSourceLabel(_ entry: PlatformDictationCalendarEntry) -> String {
        let srcs = Set(entry.sources)
        if srcs.contains("homework_pinyin") {
            return "手录"
        }
        if srcs.contains("reading_book") {
            return "伴读"
        }
        if let core = entry.coreChar, !core.isEmpty {
            return "问「\(XiaoyaTextSanitizer.clean(core))」"
        }
        return "问生字"
    }

    private func exerciseKindBadge(_ reason: String) -> String? {
        if reason.contains("重点注音") { return "注音" }
        if reason.contains("多音字") { return "多音字" }
        return nil
    }

    private func shiftCalendar(days delta: Int) {
        let base = controller.calendarStartDay
            ?? calendarData.flatMap { StudyDay($0.startDay) }
            ?? controller.snapshot.day.addingDays(-7)
        let next = base.addingDays(delta)
        controller.calendarStartDay = next
        Task { await controller.loadDictationCalendar(startDay: next) }
    }

    private func shortMD(_ iso: String) -> String {
        guard iso.count >= 10 else { return iso }
        return String(iso.dropFirst(5))
    }

    private func dayCellDateLabel(_ iso: String) -> String {
        guard iso.count >= 10 else { return iso }
        let parts = iso.split(separator: "-")
        if parts.count == 3, let month = Int(parts[1]), let day = Int(parts[2]) {
            return day == 1 ? "\(month)/1" : "\(day)"
        }
        return String(iso.suffix(2))
    }
}
