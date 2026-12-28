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
        let isSkipped = !day.isPast && day.isSkippedDay
        let errorTotal = day.counts.errorReview + day.counts.weeklyRollover
        let hasDeferred = day.counts.deferredErrors > 0 || day.counts.deferredLookups > 0
        let hasMissedLesson = day.lessons.contains(where: \.isMissed)

        let bg: Color = {
            if isSelected { return accent.opacity(0.11) }
            if isSkipped { return warmAmber.opacity(0.08) }
            if day.isToday { return accent.opacity(0.05) }
            if day.isPast && hasMissedLesson { return coralRed.opacity(0.06) }
            if day.isWeeklyRolloverDay && !day.isPast { return paperBg }
            if day.isPast { return XiaoyaPalette.subtleSurface.opacity(0.45) }
            return XiaoyaPalette.cardSurface
        }()

        let border: Color = {
            if isSelected { return accent }
            if isSkipped { return warmAmber.opacity(0.45) }
            if day.isPast && hasMissedLesson { return coralRed.opacity(0.45) }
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
                        .foregroundStyle(isSelected ? accent : (hasMissedLesson ? coralRed : (day.isPast ? muted : ink)))
                        .frame(height: 19)
                }

                // Row 2: Essential status (past checkmark/missed OR planned total count)
                Group {
                    if day.isPast {
                        if let act = day.actual {
                            Image(systemName: act.wrongCount == 0 ? "checkmark.circle.fill" : "circle.inset.filled")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(act.wrongCount == 0 ? accent : warmAmber)
                        } else if hasMissedLesson {
                            Image(systemName: "exclamationmark.circle.fill")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(coralRed)
                        } else {
                            Color.clear
                        }
                    } else if isSkipped {
                        Text("休")
                            .font(.system(size: 13, weight: .bold, design: .rounded))
                            .foregroundStyle(warmAmber)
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

                // Row 3: Source indicator dots (plus missed-lesson coral dot on past days)
                HStack(spacing: 3) {
                    if day.isPast {
                        if hasMissedLesson {
                            Circle().fill(coralRed).frame(width: 5, height: 5)
                        }
                    } else if isSkipped {
                        Text("休")
                            .font(.system(size: 13, weight: .bold, design: .rounded))
                            .foregroundStyle(warmAmber)
                    } else if day.counts.total > 0 {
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

            if !ov.missedLessons.isEmpty {
                let todayRaw = controller.dictationCalendar?.today ?? controller.snapshot.day.rawValue
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 6) {
                        Circle().fill(coralRed).frame(width: 7, height: 7)
                        Text("有 \(ov.missedLessons.count) 节逾期未默课")
                            .font(.system(size: 13.5, weight: .bold, design: .rounded))
                            .foregroundStyle(coralRed)
                    }
                    ForEach(ov.missedLessons) { missed in
                        VStack(alignment: .leading, spacing: 5) {
                            HStack(spacing: 6) {
                                Text(XiaoyaTextSanitizer.clean(missed.resolvedLabel))
                                    .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                                    .foregroundStyle(ink)
                                    .lineLimit(1)
                                Spacer(minLength: 4)
                                Text("原定 \(shortMD(missed.scheduledDay))")
                                    .font(.system(size: 13, design: .monospaced))
                                    .foregroundStyle(muted)
                            }
                            HStack(spacing: 6) {
                                Button("立即补默") {
                                    controller.startCatchUpDictation(forLessonId: missed.id)
                                }
                                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: coralRed, emphasized: true, compact: true))

                                Button("移到今天") {
                                    Task {
                                        await controller.rescheduleMissedLesson(missed.id, toDay: todayRaw)
                                    }
                                }
                                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                                .disabled(controller.isLoadingCalendar)
                            }
                        }
                        .padding(8)
                        .background(coralRed.opacity(0.05), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    let targetDeadline: String = {
                        if todayRaw < "2027-01-02" { return "2027-01-02" }
                        let baseDay = StudyDay(todayRaw) ?? controller.snapshot.day
                        return baseDay.addingDays(max(7, ov.missedLessons.count + 5)).rawValue
                    }()
                    let targetMaxNo: Int? = todayRaw < "2027-01-02" ? 18 : nil
                    Button {
                        Task {
                            await controller.rebalanceMissedLessons(deadlineDay: targetDeadline, maxLessonNo: targetMaxNo)
                        }
                    } label: {
                        Label("均衡补排至 \(targetDeadline.dropFirst(5))（一课不落）", systemImage: "calendar.badge.plus")
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, emphasized: true, compact: true))
                    .disabled(controller.isLoadingCalendar)
                }

                XiaoyaHairlineDivider()
            }

            if let vw = ov.vocabWords, let pw = ov.pinyinWords, let poly = ov.polyphoneWords {
                HStack {
                    Text("统一词库：写字 \(vw) · 识字注音 \(pw) · 多音字 \(poly)")
                        .font(.system(size: 13))
                        .foregroundStyle(muted)
                        .monospacedDigit()
                    Spacer(minLength: 6)
                    Button {
                        Task { await controller.syncChineseCurriculum() }
                    } label: {
                        Label("校准教材", systemImage: "arrow.triangle.2.circlepath")
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                    .disabled(controller.isLoadingCalendar)
                }
            }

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

    // MARK: - 2. Right Spacious Grouped Inspector (Unified Soft Word Tiles)

    private func dayInspectorColumn(data: PlatformDictationCalendarResponse, day: PlatformDictationCalendarDay?) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if let day {
                dayInspectorHeader(day: day)
                XiaoyaHairlineDivider()

                ScrollView(.vertical, showsIndicators: true) {
                    VStack(alignment: .leading, spacing: 22) {
                        if day.isPast {
                            pastDayInspectorSection(day: day)
                        } else {
                            plannedDayInspectorSection(day: day)
                        }
                    }
                    .padding(.vertical, 4)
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

                    if !day.isPast && day.isSkippedDay {
                        inspectorTag("已跳过", tint: warmAmber)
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
                            let pct = acc > 1.0 ? Int(acc.rounded()) : Int((acc * 100).rounded())
                            Text("正确率 \(pct)%")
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

            HStack(spacing: 8) {
                if !day.isPast && day.isSkippedDay {
                    Button {
                        Task { await controller.unskipChineseCalendarDay(day: day.day) }
                    } label: {
                        Label("恢复当日（取消跳过）", systemImage: "arrow.uturn.backward")
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: warmAmber, emphasized: true, compact: true))
                    .disabled(controller.isLoadingCalendar)
                } else if !day.isPast && day.counts.total > 0 {
                    Button {
                        Task { await controller.shiftChineseCalendarDay(fromDay: day.day, days: 1) }
                    } label: {
                        Label("顺延 +1 天", systemImage: "forward.end")
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: muted, compact: true))
                    .disabled(controller.isLoadingCalendar)
                }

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
    private func sessionRecapSection(act: PlatformDictationCalendarActualSummary, titlePrefix: String) -> some View {
        let actualLessons = act.lessons ?? []
        let actualSessions = act.sessions ?? []
        if !actualLessons.isEmpty || !actualSessions.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "book.closed.fill")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(accent)
                    Text(actualLessons.isEmpty ? "默写场次记录" : titlePrefix)
                        .font(.system(size: 14, weight: .bold, design: .rounded))
                        .foregroundStyle(ink)
                }

                if !actualLessons.isEmpty {
                    VStack(alignment: .leading, spacing: 5) {
                        ForEach(actualLessons) { ls in
                            let label = XiaoyaTextSanitizer.clean(ls.resolvedLabel)
                            let titlePart = ls.title.isEmpty || label.contains(ls.title) ? "" : "《\(XiaoyaTextSanitizer.clean(ls.title))》"
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                Circle().fill(accent).frame(width: 5.5, height: 5.5)
                                Text("\(label)\(titlePart)")
                                    .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                                    .foregroundStyle(ink)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }

                ForEach(actualSessions) { sess in
                    let timeText = sess.time.isEmpty ? "" : "\(sess.time) · "
                    let shortLabels = Array(NSOrderedSet(array: sess.lessonLabels.compactMap { shortLessonBadge($0) }).compactMap { $0 as? String })
                    let lessonText = shortLabels.isEmpty ? "" : "（\(shortLabels.joined(separator: "、"))）"
                    let accText: String = {
                        guard let acc = sess.accuracy else { return "" }
                        let pct = acc > 1.0 ? Int(acc.rounded()) : Int((acc * 100).rounded())
                        return " · \(pct)%"
                    }()
                    HStack(spacing: 8) {
                        Text("\(timeText)\(sess.trackLabel)\(lessonText)")
                            .font(.system(size: 13.5, weight: .medium, design: .rounded))
                            .foregroundStyle(ink)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 6)
                        Text("对 \(sess.correctCount)/\(sess.totalCount)\(accText)")
                            .font(.system(size: 13, weight: .semibold, design: .monospaced))
                            .foregroundStyle(sess.wrongCount == 0 ? accent : muted)
                            .monospacedDigit()
                    }
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(XiaoyaPalette.subtleSurface.opacity(0.65), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(accent.opacity(0.18), lineWidth: 1)
            )
        }
    }

    @ViewBuilder
    private func pastDayInspectorSection(day: PlatformDictationCalendarDay) -> some View {
        let missedHere = day.lessons.filter(\.isMissed)
        let todayRaw = controller.dictationCalendar?.today ?? controller.snapshot.day.rawValue

        if let act = day.actual {
            sessionRecapSection(act: act, titlePrefix: "当日实默课次")
        }

        if !missedHere.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(coralRed)
                    Text("当日有 \(missedHere.count) 节课尚未默写")
                        .font(.system(size: 14, weight: .bold, design: .rounded))
                        .foregroundStyle(coralRed)
                }

                ForEach(missedHere) { ls in
                    HStack(alignment: .center, spacing: 10) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(XiaoyaTextSanitizer.clean(ls.resolvedLabel))
                                .font(.system(size: 14.5, weight: .bold, design: .rounded))
                                .foregroundStyle(ink)
                            Text("含 \(ls.wordCount) 词 · \(ls.pinyinCount) 注音 · \(ls.polyphoneCount) 多音字")
                                .font(.system(size: 13))
                                .foregroundStyle(muted)
                        }
                        Spacer(minLength: 8)
                        Button("立即补默") {
                            controller.startCatchUpDictation(forLessonId: ls.id)
                        }
                        .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent, compact: true))

                        Button("移到今天") {
                            Task {
                                await controller.rescheduleMissedLesson(ls.id, toDay: todayRaw)
                            }
                        }
                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                        .disabled(controller.isLoadingCalendar)
                    }
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(coralRed.opacity(0.06), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(coralRed.opacity(0.28), lineWidth: 1)
            )
        }

        if let act = day.actual, !act.items.isEmpty {
            let wrongItems = act.items.filter(\.isWrong)
            let correctItems = act.items.filter { !$0.isWrong }

            if !wrongItems.isEmpty {
                let words = wrongItems.filter { !$0.isExercise }
                let exercises = wrongItems.filter(\.isExercise)
                let uniqueNextDays = Set(wrongItems.compactMap(\.nextReviewDay))
                let commonNextDay = uniqueNextDays.count == 1 ? uniqueNextDays.first : nil

                VStack(alignment: .leading, spacing: 10) {
                    groupHeader(
                        title: "写错待巩固",
                        count: wrongItems.count,
                        dotColor: coralRed,
                        trailingHint: commonNextDay.map { "下次复测 \(shortMD($0))" } ?? "已自动进入回滚曲线"
                    )

                    if !words.isEmpty {
                        ChineseEagerCardRows(items: words, minColumnWidth: 152, spacing: 10) { item in
                            let badge = [
                                shortLessonBadge(item.lessonLabel),
                                commonNextDay == nil ? item.nextReviewDay.map { shortMD($0) } : nil,
                            ].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "·")
                            wordTile(
                                word: XiaoyaTextSanitizer.clean(item.text),
                                pinyin: nil,
                                badgeText: badge.isEmpty ? nil : badge,
                                badgeTint: coralRed
                            )
                        }
                    }

                    if !exercises.isEmpty {
                        ChineseEagerCardRows(items: exercises, minColumnWidth: 260, spacing: 10) { item in
                            let badge = [
                                shortLessonBadge(item.lessonLabel),
                                commonNextDay == nil ? item.nextReviewDay.map { shortMD($0) } : nil,
                            ].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "·")
                            exerciseTile(
                                kind: nil,
                                text: XiaoyaTextSanitizer.clean(item.text),
                                badgeText: badge.isEmpty ? nil : badge,
                                badgeTint: coralRed
                            )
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
                        dotColor: accent,
                        trailingHint: allMastered ? "全部已掌握" : nil
                    )

                    if !words.isEmpty {
                        ChineseEagerCardRows(items: words, minColumnWidth: 152, spacing: 10) { item in
                            let badge = [
                                shortLessonBadge(item.lessonLabel),
                                item.nextReviewDay.map { shortMD($0) },
                            ].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "·")
                            wordTile(
                                word: XiaoyaTextSanitizer.clean(item.text),
                                pinyin: nil,
                                badgeText: badge.isEmpty ? nil : badge,
                                badgeTint: muted
                            )
                        }
                    }

                    if !exercises.isEmpty {
                        ChineseEagerCardRows(items: exercises, minColumnWidth: 260, spacing: 10) { item in
                            let badge = [
                                shortLessonBadge(item.lessonLabel),
                                item.nextReviewDay.map { shortMD($0) },
                            ].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "·")
                            exerciseTile(
                                kind: nil,
                                text: XiaoyaTextSanitizer.clean(item.text),
                                badgeText: badge.isEmpty ? nil : badge,
                                badgeTint: muted
                            )
                        }
                    }
                }
            }
        } else if missedHere.isEmpty {
            emptyInspectorState(
                icon: "calendar",
                title: "当天无默写记录",
                subtitle: "选择其他日期查看历史实绩或未来排期"
            )
        }
    }

    // MARK: - 2B. Planned Day Grouped Sections (Unified Word-Tile Rhythm)

    @ViewBuilder
    private func plannedDayInspectorSection(day: PlatformDictationCalendarDay) -> some View {
        if day.isSkippedDay {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "moon.zzz.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(warmAmber)
                    .padding(.top, 2)
                VStack(alignment: .leading, spacing: 4) {
                    Text("当日已设为跳过顺延")
                        .font(.system(size: 14.5, weight: .bold, design: .rounded))
                        .foregroundStyle(ink)
                    Text("原定课次与到期错词已按统一内核 v3 自动无损顺延至下一有效日，绝不漏课跳课；点击右上角「恢复当日（取消跳过）」可原样复原。")
                        .font(.system(size: 13.5))
                        .foregroundStyle(muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(warmAmber.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(warmAmber.opacity(0.32), lineWidth: 1)
            )
        }

        if day.isToday, let act = day.actual {
            sessionRecapSection(act: act, titlePrefix: "今日已默课次")
        }

        if !day.buckets.pinned.isEmpty {
            pinnedGroupSection(entries: day.buckets.pinned, targetDay: day.day)
        }

        if !day.buckets.errorReview.isEmpty {
            errorCurveGroupSection(
                title: "默错回滚",
                entries: day.buckets.errorReview,
                targetDay: day.day
            )
        }

        if !day.buckets.weeklyRollover.isEmpty {
            errorCurveGroupSection(
                title: "每周集中回滚",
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

        if day.counts.total == 0 && !day.isSkippedDay {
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
        let hasPinyin = words.contains { !$0.pinyin.isEmpty }

        return VStack(alignment: .leading, spacing: 10) {
            groupHeader(
                title: "家长指定必默",
                count: entries.count,
                dotColor: ink,
                trailingHint: nil
            )

            if !words.isEmpty {
                ChineseEagerCardRows(items: words, minColumnWidth: 152, spacing: 10) { entry in
                    wordTile(
                        word: XiaoyaTextSanitizer.clean(entry.text),
                        pinyin: hasPinyin ? XiaoyaTextSanitizer.clean(entry.pinyin) : nil,
                        badgeText: pinnedShortMeta(entry: entry, targetDay: targetDay),
                        badgeTint: muted,
                        trailingAction: parentActionView(entry: entry, targetDay: targetDay)
                    )
                }
            }

            if !exercises.isEmpty {
                ChineseEagerCardRows(items: exercises, minColumnWidth: 260, spacing: 10) { entry in
                    let kind = exerciseKindBadge(entry.reason)
                    exerciseTile(
                        kind: kind,
                        text: cleanedExerciseText(entry.text, kind: kind),
                        trailingAction: parentActionView(entry: entry, targetDay: targetDay)
                    )
                }
            }
        }
    }

    // MARK: Group 2 & 3: Error Review & Weekly Rollover (Aggregated Header + Word Tiles)

    private struct ErrorCurveSubgroup: Identifiable {
        let id: String
        let summaryLabel: String
        let commonOverdueDays: Int?
        let words: [PlatformDictationCalendarEntry]
        let exercises: [PlatformDictationCalendarEntry]
        var totalCount: Int { words.count + exercises.count }
    }

    private func errorCurveGroupSection(
        title: String,
        entries: [PlatformDictationCalendarEntry],
        targetDay: String
    ) -> some View {
        let subgroups = buildErrorCurveSubgroups(entries: entries)
        let hoistedHeaderHint: String? = subgroups.count == 1 ? subgroups.first?.summaryLabel : nil

        return VStack(alignment: .leading, spacing: 10) {
            groupHeader(
                title: title,
                count: entries.count,
                dotColor: coralRed,
                trailingHint: hoistedHeaderHint
            )

            ForEach(subgroups) { group in
                let hasPinyin = group.words.contains { !$0.pinyin.isEmpty }

                VStack(alignment: .leading, spacing: 8) {
                    if subgroups.count > 1 {
                        HStack(spacing: 6) {
                            Text(group.summaryLabel)
                                .font(.system(size: 13, weight: .semibold, design: .rounded))
                                .foregroundStyle(muted)
                            Text("· \(group.totalCount) 词")
                                .font(.system(size: 13, weight: .medium, design: .rounded))
                                .foregroundStyle(XiaoyaPalette.tertiaryInk)
                        }
                    }

                    if !group.words.isEmpty {
                        ChineseEagerCardRows(items: group.words, minColumnWidth: 152, spacing: 10) { entry in
                            let badge = errorTileUniqueBadge(entry: entry, commonOverdueDays: group.commonOverdueDays)
                            wordTile(
                                word: XiaoyaTextSanitizer.clean(entry.text),
                                pinyin: hasPinyin ? XiaoyaTextSanitizer.clean(entry.pinyin) : nil,
                                badgeText: badge,
                                badgeTint: entry.overdueDays > 0 && group.commonOverdueDays == nil ? coralRed : muted,
                                trailingAction: parentActionView(entry: entry, targetDay: targetDay)
                            )
                        }
                    }

                    if !group.exercises.isEmpty {
                        ChineseEagerCardRows(items: group.exercises, minColumnWidth: 260, spacing: 10) { entry in
                            let kind = exerciseKindBadge(entry.reason)
                            let badge = errorTileUniqueBadge(entry: entry, commonOverdueDays: group.commonOverdueDays)
                            exerciseTile(
                                kind: kind,
                                text: cleanedExerciseText(entry.text, kind: kind),
                                badgeText: badge,
                                badgeTint: coralRed,
                                trailingAction: parentActionView(entry: entry, targetDay: targetDay)
                            )
                        }
                    }
                }
            }
        }
    }

    private func buildErrorCurveSubgroups(entries: [PlatformDictationCalendarEntry]) -> [ErrorCurveSubgroup] {
        var orderedKeys: [String] = []
        var grouped: [String: [PlatformDictationCalendarEntry]] = [:]

        for entry in entries {
            let total = max(1, entry.totalStages)
            let round = min(entry.srsStage + 1, total)
            let outcome = shortNextOutcome(entry)
            let key = "\(round)/\(total)|\(outcome)"
            if grouped[key] == nil {
                orderedKeys.append(key)
            }
            grouped[key, default: []].append(entry)
        }

        return orderedKeys.map { key in
            let list = grouped[key] ?? []
            let first = list[0]
            let total = max(1, first.totalStages)
            let round = min(first.srsStage + 1, total)
            let outcome = shortNextOutcome(first)

            let uniqueOverdues = Set(list.map(\.overdueDays))
            let commonOverdue: Int? = (uniqueOverdues.count == 1 && (uniqueOverdues.first ?? 0) > 0)
                ? uniqueOverdues.first
                : nil

            var parts = ["第 \(round)/\(total) 轮"]
            if let ov = commonOverdue {
                parts.append("逾期 \(ov) 天")
            }
            parts.append(outcome)

            return ErrorCurveSubgroup(
                id: key,
                summaryLabel: parts.joined(separator: " · "),
                commonOverdueDays: commonOverdue,
                words: list.filter { !$0.isExercise },
                exercises: list.filter(\.isExercise)
            )
        }
    }

    private func errorTileUniqueBadge(entry: PlatformDictationCalendarEntry, commonOverdueDays: Int?) -> String? {
        if entry.overdueDays > 0 && commonOverdueDays == nil {
            return "逾期\(entry.overdueDays)天"
        }
        if entry.wrongCount > 0 {
            return "错\(entry.wrongCount)次"
        }
        return nil
    }

    // MARK: Group 4: Lookup / Manual Intake (Unified Word Tiles)

    private func lookupIntakeGroupSection(entries: [PlatformDictationCalendarEntry], targetDay: String) -> some View {
        let hasPinyin = entries.contains { !$0.pinyin.isEmpty }

        return VStack(alignment: .leading, spacing: 10) {
            groupHeader(
                title: "查字 / 手录",
                count: entries.count,
                dotColor: warmAmber,
                trailingHint: "首测写对即掌握"
            )

            ChineseEagerCardRows(items: entries, minColumnWidth: 152, spacing: 10) { entry in
                wordTile(
                    word: XiaoyaTextSanitizer.clean(entry.text),
                    pinyin: hasPinyin ? XiaoyaTextSanitizer.clean(entry.pinyin) : nil,
                    badgeText: shortLookupSourceLabel(entry),
                    badgeTint: warmAmber,
                    trailingAction: parentActionView(entry: entry, targetDay: targetDay)
                )
            }
        }
    }

    // MARK: Group 5: Textbook Lessons (Grouped by Lesson -> Unified Word Tiles + Clean Exercises)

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
        let singleLessonTitle = subgroups.count == 1 ? subgroups.first?.title : nil
        let headerHint: String? = {
            if let title = singleLessonTitle, !title.isEmpty {
                return allFirstTryMaster ? "\(title) · 首测写对即掌握" : title
            }
            return allFirstTryMaster ? "首测写对即掌握" : nil
        }()

        return VStack(alignment: .leading, spacing: 12) {
            groupHeader(
                title: "课本新词",
                count: entries.count,
                dotColor: accent,
                trailingHint: headerHint
            )

            ForEach(subgroups) { group in
                let hasPinyin = group.words.contains { !$0.pinyin.isEmpty }

                VStack(alignment: .leading, spacing: 10) {
                    if subgroups.count > 1, !group.title.isEmpty {
                        HStack(spacing: 6) {
                            Text(group.title)
                                .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                                .foregroundStyle(muted)
                            Text("· \(group.totalCount) 题")
                                .font(.system(size: 13, weight: .medium, design: .rounded))
                                .foregroundStyle(XiaoyaPalette.tertiaryInk)
                        }
                    }

                    if !group.words.isEmpty {
                        ChineseEagerCardRows(items: group.words, minColumnWidth: 152, spacing: 10) { entry in
                            let badge: String? = {
                                if let nxt = entry.nextIfCorrectDay {
                                    return "对→\(shortMD(nxt))"
                                }
                                return entry.isSupplement ? "补" : nil
                            }()
                            wordTile(
                                word: XiaoyaTextSanitizer.clean(entry.text),
                                pinyin: hasPinyin ? XiaoyaTextSanitizer.clean(entry.pinyin) : nil,
                                badgeText: badge,
                                badgeTint: entry.isSupplement ? accent : muted,
                                trailingAction: parentActionView(entry: entry, targetDay: targetDay)
                            )
                        }
                    }

                    if !group.exercises.isEmpty {
                        ChineseEagerCardRows(items: group.exercises, minColumnWidth: 260, spacing: 10) { entry in
                            let kind = exerciseKindBadge(entry.reason)
                            exerciseTile(
                                kind: kind,
                                text: cleanedExerciseText(entry.text, kind: kind),
                                trailingAction: parentActionView(entry: entry, targetDay: targetDay)
                            )
                        }
                    }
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
                title = XiaoyaTextSanitizer.clean(ref.resolvedLabel)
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
            XiaoyaHairlineDivider()
            groupHeader(
                title: "超出当日配额 · 顺延次日",
                count: errors.count + lookups.count,
                dotColor: muted,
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

    // MARK: Shared Unified Components (Borderless Soft Tiles + Calm Dot Headers)

    private func groupHeader(
        title: String,
        count: Int,
        dotColor: Color,
        trailingHint: String?
    ) -> some View {
        HStack(alignment: .center, spacing: 7) {
            Circle()
                .fill(dotColor)
                .frame(width: 7.5, height: 7.5)

            Text(title)
                .font(.system(size: 14.5, weight: .bold, design: .rounded))
                .foregroundStyle(ink)

            Text("\(count)")
                .font(.system(size: 13, weight: .semibold, design: .monospaced))
                .foregroundStyle(muted)
                .monospacedDigit()

            Spacer(minLength: 8)

            if let hint = trailingHint, !hint.isEmpty {
                Text(hint)
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .foregroundStyle(muted)
                    .lineLimit(1)
            }
        }
    }

    private func wordTile(
        word: String,
        pinyin: String?,
        badgeText: String? = nil,
        badgeTint: Color = XiaoyaPalette.secondaryInk,
        trailingAction: AnyView? = nil
    ) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .center, spacing: 4) {
                Text(word)
                    .font(.custom("STKaiti", size: 19).weight(.bold))
                    .foregroundStyle(ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)

                Spacer(minLength: 4)

                if let badgeText, !badgeText.isEmpty {
                    Text(badgeText)
                        .font(.system(size: 13, weight: .medium, design: .rounded))
                        .foregroundStyle(badgeTint)
                        .lineLimit(1)
                        .layoutPriority(1)
                }

                if let trailingAction {
                    trailingAction
                }
            }

            if let pinyin {
                Text(pinyin.isEmpty ? " " : pinyin)
                    .font(.system(size: 13, weight: .regular, design: .rounded))
                    .foregroundStyle(muted)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(XiaoyaPalette.subtleSurface.opacity(0.68), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func exerciseTile(
        kind: String?,
        text: String,
        badgeText: String? = nil,
        badgeTint: Color = XiaoyaPalette.secondaryInk,
        trailingAction: AnyView? = nil
    ) -> some View {
        HStack(alignment: .center, spacing: 8) {
            if let kind, !kind.isEmpty {
                Text(kind)
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(accent)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 1)
                    .background(accent.opacity(0.10), in: Capsule())
            }

            Text(text)
                .font(.system(size: 14, weight: .medium, design: .rounded))
                .foregroundStyle(ink)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 4)

            if let badgeText, !badgeText.isEmpty {
                Text(badgeText)
                    .font(.system(size: 13, weight: .medium, design: .monospaced))
                    .foregroundStyle(badgeTint)
            }

            if let trailingAction {
                trailingAction
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(XiaoyaPalette.subtleSurface.opacity(0.68), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func parentActionView(entry: PlatformDictationCalendarEntry, targetDay: String) -> AnyView? {
        guard controller.isParentWordManagerUnlocked, let wid = entry.wordId else { return nil }
        if entry.bucket == "pinned" {
            return AnyView(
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
                .buttonStyle(XiaoyaIconButtonStyle(size: 22, tint: muted, circular: true))
                .help("移出今日必默")
            )
        }
        if targetDay == controller.snapshot.day.rawValue {
            return AnyView(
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
                .buttonStyle(XiaoyaIconButtonStyle(size: 22, tint: muted, circular: true))
                .help("推迟到明天")
            )
        }
        return nil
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
            parts.append("原定\(shortMD(pd))")
        }
        if entry.wrongCount > 0 {
            parts.append("错\(entry.wrongCount)次")
        }
        return parts.isEmpty ? nil : parts.joined(separator: "·")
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

    private func cleanedExerciseText(_ raw: String, kind: String?) -> String {
        var text = XiaoyaTextSanitizer.clean(raw)
        if let kind {
            for sep in ["·", " · ", "：", ":"] {
                let prefix = "\(kind)\(sep)"
                if text.hasPrefix(prefix) {
                    text = String(text.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
                    break
                }
            }
        }
        return text
    }

    private func shiftCalendar(days delta: Int) {
        let base = controller.calendarStartDay
            ?? calendarData.flatMap { StudyDay($0.startDay) }
            ?? controller.snapshot.day.addingDays(-7)
        let next = base.addingDays(delta)
        controller.calendarStartDay = next
        Task { await controller.loadDictationCalendar(startDay: next) }
    }

    private func shortLessonBadge(_ raw: String?) -> String? {
        guard let raw else { return nil }
        var text = XiaoyaTextSanitizer.clean(raw).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        for delimiter in ["《", "（", "("] {
            if let idx = text.range(of: delimiter)?.lowerBound {
                let prefix = String(text[..<idx]).trimmingCharacters(in: .whitespacesAndNewlines)
                if !prefix.isEmpty {
                    text = prefix
                    break
                }
            }
        }
        if text.hasPrefix("语文园地") {
            text = String(text.dropFirst(2))
        }
        return text.count > 6 ? String(text.prefix(6)) : text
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
