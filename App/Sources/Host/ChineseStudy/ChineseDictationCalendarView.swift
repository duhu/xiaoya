import AppKit
import SwiftUI
import XiaoyaCore
import XiaoyaPlatform

// MARK: - Transparent Dictation Plan Calendar (Past Actuals + Today 4-Source + Future Dynamic Rollover)

@MainActor
struct ChineseDictationCalendarView: View {
    @ObservedObject var controller: ChineseStudyController
    let accent: Color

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
        VStack(alignment: .leading, spacing: 12) {
            topPoolTransparencyHeader

            if let data = calendarData {
                HStack(alignment: .top, spacing: 14) {
                    calendarGridColumn(data: data)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)

                    dayInspectorColumn(data: data, day: selectedDayData)
                        .frame(width: 400)
                        .frame(maxHeight: .infinity)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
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

    // MARK: - 1. Top Pool Overview & Rule Transparency Bar

    private var topPoolTransparencyHeader: some View {
        let ov = calendarData?.poolOverview
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                HStack(spacing: 7) {
                    Image(systemName: "calendar")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(accent)
                    Text("默写动态日历")
                        .font(.system(size: 16.5, weight: .bold, design: .rounded))
                        .foregroundStyle(ink)
                    if let start = calendarData?.startDay, let end = calendarData?.endDay {
                        Text("\(shortMD(start)) – \(shortMD(end))")
                            .font(.system(size: 13.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(muted)
                    }
                }

                Spacer(minLength: 8)

                // Navigation buttons
                HStack(spacing: 6) {
                    Button {
                        shiftCalendar(days: -14)
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 13, weight: .bold))
                    }
                    .buttonStyle(XiaoyaIconButtonStyle(size: 28, tint: muted, circular: false))
                    .help("前两周")

                    Button("回到今天") {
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
                    .buttonStyle(XiaoyaIconButtonStyle(size: 28, tint: muted, circular: false))
                    .help("后两周")
                }

                Button {
                    showAlgorithmPopover.toggle()
                } label: {
                    Label("算法公开说明", systemImage: "info.circle")
                }
                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, emphasized: showAlgorithmPopover, compact: true))
                .popover(isPresented: $showAlgorithmPopover, arrowEdge: .bottom) {
                    algorithmExplanationPopover(ov: ov)
                }

                Button {
                    Task { await controller.loadDictationCalendar(startDay: controller.calendarStartDay) }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 13.5, weight: .semibold))
                }
                .buttonStyle(XiaoyaIconButtonStyle(size: 28, tint: muted, circular: false))
                .disabled(controller.isLoadingCalendar)
                .help("重新计算动态日历")
            }

            if let ov {
                HStack(spacing: 12) {
                    poolMetricPill(
                        icon: "arrow.counterclockwise.circle.fill",
                        label: "待回滚错词",
                        value: "\(ov.totalActiveErrors) 词",
                        detail: ov.deferredErrorsToday > 0
                            ? "今日 \(ov.dueErrorsToday) · 顺延 \(ov.deferredErrorsToday)"
                            : "今日安排 \(ov.dueErrorsToday)",
                        tint: ov.totalActiveErrors > 0 ? coralRed : accent
                    )

                    XiaoyaHairlineDivider(vertical: true, inset: 2)
                        .frame(height: 22)

                    poolMetricPill(
                        icon: "character.magnifyingglass",
                        label: "待消化查字/手录",
                        value: "\(ov.totalLookupBacklog) 词",
                        detail: ov.deferredLookupsToday > 0
                            ? "今日 \(ov.dueLookupsToday) · 排队 \(ov.deferredLookupsToday)"
                            : "今日带入 \(ov.dueLookupsToday)",
                        tint: warmAmber
                    )

                    XiaoyaHairlineDivider(vertical: true, inset: 2)
                        .frame(height: 22)

                    let rs = ov.rulesSummary
                    let chain = rs.ebbinghausIntervalsDays.map { "+\($0)" }.joined(separator: "/")
                    poolMetricPill(
                        icon: "slider.horizontal.3",
                        label: "当前规则",
                        value: "\(rs.totalRounds)轮(\(chain)天)",
                        detail: "错词≤\(rs.dailyReviewLimit) · 查字≤\(rs.dailyLookupLimit) · \(rs.weeklyRolloverLabel)大回滚",
                        tint: accent
                    )

                    Spacer(minLength: 4)

                    if !ov.missedLessons.isEmpty {
                        HStack(spacing: 5) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(warmAmber)
                            Text("往期漏课 \(ov.missedLessons.count) 节")
                                .font(.system(size: 13.5, weight: .bold, design: .rounded))
                                .foregroundStyle(warmAmber)
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(warmAmber.opacity(0.10), in: Capsule())
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background(XiaoyaPalette.cardSurface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(ink.opacity(0.08), lineWidth: 1))
            }
        }
    }

    private func poolMetricPill(icon: String, label: String, value: String, detail: String, tint: Color) -> some View {
        HStack(spacing: 7) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(tint)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 5) {
                    Text(label)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(muted)
                    Text(value)
                        .font(.system(size: 13.5, weight: .bold, design: .rounded))
                        .foregroundStyle(ink)
                        .monospacedDigit()
                }
                Text(detail)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(muted)
                    .lineLimit(1)
            }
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

    // MARK: - 2. Left 7-Column Calendar Grid

    private func calendarGridColumn(data: PlatformDictationCalendarResponse) -> some View {
        let weeks = stride(from: 0, to: data.days.count, by: 7).map { idx in
            Array(data.days[idx..<min(idx + 7, data.days.count)])
        }

        return VStack(alignment: .leading, spacing: 8) {
            // Weekday column headers
            HStack(spacing: 6) {
                ForEach(Array(weekdayHeaders.enumerated()), id: \.offset) { idx, title in
                    let isRolloverCol = (idx + 1) == data.poolOverview.rulesSummary.weeklyRolloverWeekday
                    HStack(spacing: 4) {
                        Text("周\(title)")
                            .font(.system(size: 13.5, weight: .bold, design: .rounded))
                            .foregroundStyle(isRolloverCol ? accent : muted)
                        if isRolloverCol {
                            Text("回滚日")
                                .font(.system(size: 13, weight: .semibold, design: .rounded))
                                .foregroundStyle(accent)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 4)
                }
            }

            // 4-Week Grid
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 7) {
                    ForEach(Array(weeks.enumerated()), id: \.offset) { _, week in
                        HStack(spacing: 7) {
                            ForEach(week) { day in
                                calendarDayCell(day: day)
                            }
                        }
                    }
                }
                .padding(.vertical, 1)
            }

            // Legend Strip
            HStack(spacing: 14) {
                legendDot(color: accent, label: "课本新词")
                legendDot(color: coralRed, label: "默错回滚")
                legendDot(color: warmAmber, label: "查字/手录")
                legendDot(color: ink, label: "家长指定")
                Spacer()
                Text("点击任意日期查看当日逐词来源与排期理由")
                    .font(.system(size: 13))
                    .foregroundStyle(muted)
            }
            .padding(.horizontal, 4)
            .padding(.top, 2)
        }
        .padding(14)
        .background(XiaoyaPalette.cardSurface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(ink.opacity(0.08), lineWidth: 1))
    }

    private func legendDot(color: Color, label: String) -> some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(label)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(muted)
        }
    }

    private func calendarDayCell(day: PlatformDictationCalendarDay) -> some View {
        let isSelected = (selectedDayData?.day == day.day)
        let hasMissed = day.lessons.contains(where: \.isMissed)
        let errorTotal = day.counts.errorReview + day.counts.weeklyRollover
        let hasDeferred = day.counts.deferredErrors > 0 || day.counts.deferredLookups > 0

        let bg: Color = {
            if isSelected { return accent.opacity(0.09) }
            if day.isToday { return accent.opacity(0.045) }
            if day.isWeeklyRolloverDay && !day.isPast { return paperBg }
            if day.isPast { return XiaoyaPalette.subtleSurface.opacity(0.65) }
            return XiaoyaPalette.cardSurface
        }()

        let border: Color = {
            if isSelected { return accent }
            if day.isToday { return accent.opacity(0.55) }
            if hasMissed { return warmAmber.opacity(0.55) }
            return ink.opacity(0.08)
        }()

        return Button {
            selectedDayKey = day.day
        } label: {
            VStack(alignment: .leading, spacing: 5) {
                // Row 1: Date + Today / Rollover tag
                HStack(spacing: 4) {
                    Text(dayCellDateLabel(day.day))
                        .font(.system(size: 14, weight: day.isToday || isSelected ? .heavy : .bold, design: .monospaced))
                        .foregroundStyle(day.isToday ? accent : (day.isPast ? muted : ink))
                    Spacer(minLength: 2)
                    if day.isToday {
                        Text("今")
                            .font(.system(size: 13, weight: .bold, design: .rounded))
                            .foregroundStyle(contrast.onFill)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(accent, in: Capsule())
                    } else if day.isWeeklyRolloverDay && !day.isPast {
                        Image(systemName: "arrow.triangle.2.circlepath")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(accent)
                    } else if hasMissed {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(warmAmber)
                    }
                }

                // Row 2: Lesson short title or Weekly Rollover label
                if let firstLesson = day.lessons.first {
                    Text("L\(firstLesson.lessonNo) \(XiaoyaTextSanitizer.clean(firstLesson.title))")
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .foregroundStyle(hasMissed ? warmAmber : (day.isPast ? muted : ink))
                        .lineLimit(1)
                } else if day.isWeeklyRolloverDay && !day.isPast {
                    Text("周日大回滚")
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .foregroundStyle(accent)
                        .lineLimit(1)
                } else {
                    Text(" ")
                        .font(.system(size: 13))
                }

                Spacer(minLength: 2)

                // Row 3: Past actual OR 4-source structured chips
                if day.isPast {
                    if let act = day.actual {
                        HStack(spacing: 4) {
                            Image(systemName: act.wrongCount == 0 ? "checkmark.circle.fill" : "circle.inset.filled")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(act.wrongCount == 0 ? accent : warmAmber)
                            Text("\(act.correctCount)/\(act.totalCount)")
                                .font(.system(size: 13, weight: .bold, design: .monospaced))
                                .foregroundStyle(ink)
                        }
                    } else if hasMissed {
                        Text("漏默待补")
                            .font(.system(size: 13, weight: .bold, design: .rounded))
                            .foregroundStyle(warmAmber)
                    } else {
                        Text("休默")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(XiaoyaPalette.tertiaryInk)
                    }
                } else if day.counts.total > 0 {
                    HStack(spacing: 4) {
                        if day.counts.pinned > 0 {
                            sourceMiniChip("定\(day.counts.pinned)", color: ink)
                        }
                        if day.counts.lesson > 0 {
                            sourceMiniChip("新\(day.counts.lesson)", color: accent)
                        }
                        if errorTotal > 0 {
                            sourceMiniChip("错\(errorTotal)", color: coralRed)
                        }
                        if day.counts.lookupIntake > 0 {
                            sourceMiniChip("查\(day.counts.lookupIntake)", color: warmAmber)
                        }
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                } else {
                    Text(hasDeferred ? "顺延待排" : "无安排")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(XiaoyaPalette.tertiaryInk)
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 96, alignment: .topLeading)
            .background(bg, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(border, lineWidth: isSelected ? 1.8 : 1)
            )
        }
        .buttonStyle(.plain)
        .xiaoyaPointerHover()
    }

    private func sourceMiniChip(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.system(size: 13, weight: .bold, design: .rounded))
            .foregroundStyle(color)
            .monospacedDigit()
    }

    // MARK: - 3. Right Day Structured Inspector

    private func dayInspectorColumn(data: PlatformDictationCalendarResponse, day: PlatformDictationCalendarDay?) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if let day {
                dayInspectorHeader(day: day)
                XiaoyaHairlineDivider()

                ScrollView(.vertical, showsIndicators: true) {
                    VStack(alignment: .leading, spacing: 14) {
                        let missedHere = day.lessons.filter(\.isMissed)
                        if !missedHere.isEmpty {
                            missedLessonsSection(missedHere)
                        }
                        if day.isPast {
                            pastDayInspectorSection(day: day, hasMissed: !missedHere.isEmpty)
                        } else {
                            plannedDayInspectorSection(day: day)
                        }
                    }
                    .padding(.trailing, 4)
                }

                XiaoyaHairlineDivider()
                HStack(spacing: 8) {
                    Button {
                        controller.unlockParentWordManager {
                            controller.screen = .wordBank
                        }
                    } label: {
                        Label("去词库挑词 / 编辑", systemImage: "slider.horizontal.3")
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                    Spacer()
                }
            }
        }
        .padding(14)
        .background(XiaoyaPalette.cardSurface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(ink.opacity(0.08), lineWidth: 1))
    }

    @ViewBuilder
    private func dayInspectorHeader(day: PlatformDictationCalendarDay) -> some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(day.day)
                        .font(.system(size: 17, weight: .bold, design: .monospaced))
                        .foregroundStyle(ink)
                    Text("周\(weekdayHeaders[max(0, min(6, day.weekday - 1))])")
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                        .foregroundStyle(muted)
                }
                HStack(spacing: 6) {
                    if day.isToday {
                        inspectorTag("今日实时清单", tint: accent)
                    } else if day.isPast {
                        inspectorTag("历史实绩", tint: muted)
                    } else {
                        inspectorTag("动态滚动推演", tint: accent)
                    }
                    if day.isWeeklyRolloverDay {
                        inspectorTag("每周回滚日", tint: coralRed)
                    }
                }
            }

            Spacer(minLength: 4)

            if day.isToday && day.counts.total > 0 {
                Button {
                    controller.startDictation()
                } label: {
                    Label("开始默写", systemImage: "play.fill")
                }
                .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent, compact: true))
            }
        }

        if !day.isPast {
            let errCount = day.counts.errorReview + day.counts.weeklyRollover
            Text("共 \(day.counts.total) 题 · 指定 \(day.counts.pinned) · 新课 \(day.counts.lesson) · 错词 \(errCount) · 查字 \(day.counts.lookupIntake)")
                .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                .foregroundStyle(muted)
                .monospacedDigit()
        } else if let act = day.actual {
            Text("共默 \(act.totalCount) 题 · 对 \(act.correctCount) · 错 \(act.wrongCount)（\(act.sessionCount) 场）")
                .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                .foregroundStyle(muted)
                .monospacedDigit()
        }
    }

    private func missedLessonsSection(_ missedHere: [PlatformDictationCalendarLessonRef]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(missedHere) { ls in
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(warmAmber)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("第 \(ls.lessonNo) 课《\(XiaoyaTextSanitizer.clean(ls.title))》尚未默写")
                            .font(.system(size: 14, weight: .bold, design: .rounded))
                            .foregroundStyle(ink)
                        Text("含 \(ls.wordCount) 词 · \(ls.pinyinCount) 注音 · \(ls.polyphoneCount) 多音字")
                            .font(.system(size: 13))
                            .foregroundStyle(muted)
                    }
                    Spacer()
                    Button("今日补默") {
                        controller.startMissedLessonDictation(ls.id)
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, emphasized: true, compact: true))
                }
                .padding(10)
                .background(warmAmber.opacity(0.08), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            }
        }
    }

    @ViewBuilder
    private func pastDayInspectorSection(day: PlatformDictationCalendarDay, hasMissed: Bool) -> some View {
        if let act = day.actual, !act.items.isEmpty {
            VStack(alignment: .leading, spacing: 7) {
                Text("实绩明细（\(act.items.count) 题）")
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .foregroundStyle(ink)
                ForEach(act.items) { it in
                    HStack(spacing: 8) {
                        Image(systemName: it.isWrong ? "xmark.circle.fill" : "checkmark.circle.fill")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(it.isWrong ? coralRed : accent)
                        Text(XiaoyaTextSanitizer.clean(it.text))
                            .font(.custom("STKaiti", size: it.isExercise ? 16 : 19).weight(.bold))
                            .foregroundStyle(ink)
                            .lineLimit(1)
                        Spacer()
                        if let nxt = it.nextReviewDay {
                            Text("下次 \(shortMD(nxt))")
                                .font(.system(size: 13, weight: .medium, design: .monospaced))
                                .foregroundStyle(it.isWrong ? coralRed : muted)
                        } else {
                            Text("已掌握")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(accent)
                        }
                    }
                    .padding(.vertical, 3)
                }
            }
        } else if !hasMissed {
            Text("当天无默写记录")
                .font(.system(size: 14))
                .foregroundStyle(muted)
                .padding(.vertical, 12)
        }
    }

    @ViewBuilder
    private func plannedDayInspectorSection(day: PlatformDictationCalendarDay) -> some View {
        if !day.buckets.pinned.isEmpty {
            bucketSection(title: "家长指定必默", icon: "pin.fill", tint: ink, entries: day.buckets.pinned, targetDay: day.day)
        }
        if !day.buckets.errorReview.isEmpty {
            bucketSection(title: "默错回滚", icon: "arrow.counterclockwise.circle.fill", tint: coralRed, entries: day.buckets.errorReview, targetDay: day.day)
        }
        if !day.buckets.weeklyRollover.isEmpty {
            bucketSection(title: "每周集中回滚", icon: "arrow.triangle.2.circlepath", tint: coralRed, entries: day.buckets.weeklyRollover, targetDay: day.day)
        }
        if !day.buckets.lookupIntake.isEmpty {
            bucketSection(title: "查字 / 手录词滚入", icon: "character.magnifyingglass", tint: warmAmber, entries: day.buckets.lookupIntake, targetDay: day.day)
        }
        if !day.buckets.lesson.isEmpty {
            bucketSection(title: "课本新词", icon: "book.closed.fill", tint: accent, entries: day.buckets.lesson, targetDay: day.day)
        }
        if !day.deferredErrors.isEmpty || !day.deferredLookups.isEmpty {
            deferredOverflowSection(errors: day.deferredErrors, lookups: day.deferredLookups)
        }
        if day.counts.total == 0 {
            Text("当天暂无排课或到期回滚词")
                .font(.system(size: 14))
                .foregroundStyle(muted)
                .padding(.vertical, 12)
        }
    }

    private func deferredOverflowSection(
        errors: [PlatformDictationCalendarEntry],
        lookups: [PlatformDictationCalendarEntry]
    ) -> some View {
        let errNames = errors.prefix(12).map { XiaoyaTextSanitizer.clean($0.text) }.joined(separator: "、")
        let lkpNames = lookups.prefix(12).map { XiaoyaTextSanitizer.clean($0.text) }.joined(separator: "、")
        return VStack(alignment: .leading, spacing: 6) {
            XiaoyaHairlineDivider()
            HStack(spacing: 6) {
                Image(systemName: "clock.arrow.circlepath")
                    .font(.system(size: 13.5, weight: .bold))
                    .foregroundStyle(muted)
                Text("超出当日配额 · 自动顺延至次日（\(errors.count + lookups.count) 词）")
                    .font(.system(size: 13.5, weight: .bold, design: .rounded))
                    .foregroundStyle(muted)
            }
            if !errors.isEmpty {
                Text("错词顺延（\(errors.count)）：\(errNames)\(errors.count > 12 ? "…" : "")")
                    .font(.system(size: 13))
                    .foregroundStyle(coralRed.opacity(0.85))
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !lookups.isEmpty {
                Text("查字顺延（\(lookups.count)）：\(lkpNames)\(lookups.count > 12 ? "…" : "")")
                    .font(.system(size: 13))
                    .foregroundStyle(muted)
                    .fixedSize(horizontal: false, vertical: true)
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

    private func bucketSection(
        title: String,
        icon: String,
        tint: Color,
        entries: [PlatformDictationCalendarEntry],
        targetDay: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 13.5, weight: .bold))
                    .foregroundStyle(tint)
                Text("\(title)（\(entries.count)）")
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .foregroundStyle(tint)
            }

            ForEach(entries) { entry in
                HStack(alignment: .top, spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(XiaoyaTextSanitizer.clean(entry.text))
                                .font(.custom("STKaiti", size: entry.isExercise ? 16 : 20).weight(.bold))
                                .foregroundStyle(ink)
                                .lineLimit(1)
                            if !entry.pinyin.isEmpty && !entry.isExercise {
                                Text(XiaoyaTextSanitizer.clean(entry.pinyin))
                                    .font(.system(size: 13, weight: .medium, design: .rounded))
                                    .foregroundStyle(muted)
                                    .lineLimit(1)
                            }
                        }
                        Text(entry.reason)
                            .font(.system(size: 13))
                            .foregroundStyle(muted)
                            .lineLimit(1)
                        if !entry.nextIfCorrectLabel.isEmpty {
                            Text(entry.nextIfCorrectLabel)
                                .font(.system(size: 13))
                                .foregroundStyle(tint.opacity(0.85))
                                .lineLimit(1)
                        }
                    }
                    Spacer(minLength: 4)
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
                .padding(.vertical, 4)
                XiaoyaHairlineDivider()
            }
        }
    }

    // MARK: - Helpers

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
        let dayPart = String(iso.suffix(2))
        if dayPart == "01" {
            return String(iso.dropFirst(5))
        }
        return String(Int(dayPart) ?? 1)
    }
}
