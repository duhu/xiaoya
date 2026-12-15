import SwiftUI
import XiaoyaCore
import XiaoyaPlatform

// MARK: - Shared Rainbow Praise Diary Section (Reused by Footprints & Dabing Archive Overlay)

@MainActor
struct HomeworkPraiseDiarySection: View {
    @ObservedObject var praiseService: HomeworkPraiseService
    @ObservedObject var dabingVoice: DabingVoiceController
    let accent: Color
    var maxItems: Int? = nil

    @State private var expandedDays: Set<String> = []
    @State private var playingPraiseDay: String? = nil

    private var contrast: XiaoyaAccentContrast { XiaoyaAccentContrast(accent) }

    var body: some View {
        let displayed = maxItems.map { Array(praiseService.records.prefix($0)) } ?? praiseService.records

        VStack(alignment: .leading, spacing: 14) {
            XiaoyaSectionHeader(
                title: "大饼通关日记",
                symbol: "sparkles",
                trailingText: praiseService.records.isEmpty
                    ? "每日作业全清后自动记录"
                    : "已珍藏 \(praiseService.records.count) 篇通关日记"
            )

            if displayed.isEmpty {
                HStack(spacing: 12) {
                    Image(systemName: "text.book.closed")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(accent)
                        .frame(width: 40, height: 40)
                        .background(accent.opacity(0.10), in: Circle())

                    VStack(alignment: .leading, spacing: 3) {
                        Text("还没有写下第一篇通关日记")
                            .font(XiaoyaType.rounded(15.5, weight: .semibold))
                            .foregroundStyle(XiaoyaPalette.ink)
                        Text("每次把当日全部作业积木消掉，大饼就会把今天的高光成绩和鼓励记在这里。")
                            .font(XiaoyaType.rounded(14, weight: .regular))
                            .foregroundStyle(XiaoyaPalette.secondaryInk)
                    }
                    Spacer(minLength: 0)
                }
                .padding(14)
                .background(XiaoyaPalette.subtleSurface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            } else {
                VStack(spacing: 12) {
                    ForEach(displayed) { record in
                        praiseRecordRow(record)
                    }
                }
            }
        }
        .xiaoyaPaperCard(cornerRadius: 20, padding: 20)
        .onChange(of: dabingVoice.state) { _, newState in
            if newState == .idle {
                playingPraiseDay = nil
            }
        }
        .onDisappear {
            if playingPraiseDay != nil {
                playingPraiseDay = nil
                dabingVoice.stopProactiveIfSpeaking()
            }
        }
    }

    private func praiseRecordRow(_ record: HomeworkPraiseRecord) -> some View {
        let isExpanded = expandedDays.contains(record.day)
        let isSpeakingThis = playingPraiseDay == record.day && dabingVoice.state == .speaking

        return VStack(alignment: .leading, spacing: 10) {
            // Header: Day + Badges + Replay Voice
            HStack(spacing: 8) {
                Text(Self.formatDayLabel(record.day))
                    .font(XiaoyaType.rounded(16, weight: .bold))
                    .foregroundStyle(XiaoyaPalette.ink)

                if record.isEarlyFinish {
                    HStack(spacing: 4) {
                        Image(systemName: "bolt.fill")
                            .font(.system(size: 13, weight: .bold))
                        Text("\(record.deadlineTime) 前完成")
                            .font(XiaoyaType.rounded(13, weight: .semibold))
                    }
                    .foregroundStyle(contrast.onPaper)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(accent.opacity(0.12), in: Capsule())
                }

                if record.isPreview {
                    Text("预览")
                        .font(XiaoyaType.rounded(13, weight: .semibold))
                        .foregroundStyle(XiaoyaPalette.statusAmber)
                        .padding(.horizontal, 7.5)
                        .padding(.vertical, 2.5)
                        .background(XiaoyaPalette.statusAmber.opacity(0.12), in: Capsule())
                }

                Spacer(minLength: 6)

                Button {
                    playingPraiseDay = nil
                    praiseService.replayCelebration(for: record)
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "sparkles")
                            .font(.system(size: 13, weight: .semibold))
                        Text("回放庆典")
                            .font(XiaoyaType.rounded(13.5, weight: .semibold))
                    }
                    .foregroundStyle(XiaoyaPalette.ink)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4.5)
                    .background(XiaoyaPalette.subtleSurface, in: Capsule())
                    .overlay(
                        Capsule().strokeBorder(XiaoyaPalette.hairline, lineWidth: 0.9)
                    )
                }
                .buttonStyle(.plain)
                .xiaoyaPointerHover()
                .help("重新播放当天的全屏烟花与大饼欢呼庆典")

                Button {
                    playingPraiseDay = record.day
                    praiseService.replayPraiseVoice(record.praiseText)
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: isSpeakingThis ? "waveform" : "speaker.wave.2.fill")
                            .font(.system(size: 13, weight: .semibold))
                        Text(isSpeakingThis ? "正在夸夸" : "再夸一遍")
                            .font(XiaoyaType.rounded(13.5, weight: .semibold))
                    }
                    .foregroundStyle(contrast.onPaper)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4.5)
                    .background(accent.opacity(isSpeakingThis ? 0.20 : 0.11), in: Capsule())
                }
                .buttonStyle(.plain)
                .xiaoyaPointerHover()
            }

            // Dabing Rainbow Praise Quote
            Text(record.praiseText)
                .font(XiaoyaType.rounded(15.5, weight: .medium))
                .foregroundStyle(XiaoyaPalette.ink)
                .lineSpacing(4.5)
                .fixedSize(horizontal: false, vertical: true)
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(XiaoyaPalette.warmPaper, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(Color(red: 0.86, green: 0.68, blue: 0.34).opacity(0.28), lineWidth: 0.9)
                )

            // Reward Metadata + Expandable Task List
            HStack(spacing: 8) {
                metaPill(symbol: "checkmark.circle.fill", text: "\(record.tasks.count) 项 · \(record.effectiveMinutes) 分钟", tint: XiaoyaPalette.secondaryInk)

                if record.bonusStars > 0 {
                    metaPill(symbol: "star.fill", text: "+\(record.bonusStars) 星", tint: Color(red: 0.78, green: 0.50, blue: 0.08))
                }
                if record.dabingBonusXp > 0 {
                    metaPill(symbol: "heart.fill", text: "+\(record.dabingBonusXp) 亲密", tint: Color(red: 0.80, green: 0.34, blue: 0.45))
                }
                if record.treeBonusEnergy > 0 {
                    metaPill(symbol: "leaf.fill", text: "+\(record.treeBonusEnergy) 能量", tint: contrast.onPaper)
                }

                Spacer(minLength: 4)

                if !record.tasks.isEmpty {
                    Button {
                        withAnimation(.snappy(duration: 0.2)) {
                            if isExpanded {
                                expandedDays.remove(record.day)
                            } else {
                                expandedDays.insert(record.day)
                            }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text(isExpanded ? "收起清单" : "作业清单")
                                .font(XiaoyaType.rounded(13.5, weight: .semibold))
                            Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                                .font(.system(size: 13, weight: .semibold))
                        }
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                    }
                    .buttonStyle(.plain)
                    .xiaoyaPointerHover()
                }
            }

            if isExpanded {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(record.tasks) { task in
                        HStack(spacing: 8) {
                            Circle()
                                .fill(HomeworkSubjectStyle.color(for: task.subject))
                                .frame(width: 6.5, height: 6.5)
                            Text(task.displayLabel)
                                .font(XiaoyaType.rounded(14, weight: .medium))
                                .foregroundStyle(XiaoyaPalette.ink)
                            Spacer(minLength: 6)
                            let mins = task.actualMinutes > 0 ? task.actualMinutes : task.estimatedMinutes
                            Text("\(mins) 分钟")
                                .font(XiaoyaType.mono(13, weight: .medium))
                                .foregroundStyle(XiaoyaPalette.tertiaryInk)
                        }
                    }
                }
                .padding(.top, 4)
                .padding(.horizontal, 6)
            }
        }
        .padding(14)
        .background(XiaoyaPalette.cardSurface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(XiaoyaPalette.hairline, lineWidth: 0.9)
        )
    }

    private func metaPill(symbol: String, text: String, tint: Color) -> some View {
        HStack(spacing: 4) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .semibold))
            Text(text)
                .font(XiaoyaType.rounded(13, weight: .semibold))
        }
        .foregroundStyle(tint)
        .padding(.horizontal, 8)
        .padding(.vertical, 3.5)
        .background(XiaoyaPalette.subtleSurface, in: Capsule())
    }

    private static func formatDayLabel(_ day: String) -> String {
        let today = PlatformHomeworkTask.localDay()
        if day == today { return "今天（\(day)）" }
        if let yesterdayDate = Calendar.current.date(byAdding: .day, value: -1, to: Date()),
           day == PlatformHomeworkTask.localDay(yesterdayDate) {
            return "昨天（\(day)）"
        }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        if let date = formatter.date(from: day) {
            let out = DateFormatter()
            out.locale = Locale(identifier: "zh_CN")
            out.dateFormat = "M月d日 EEEE"
            return out.string(from: date)
        }
        return day
    }
}

// MARK: - Standalone Archive Overlay (Opened from Dabing Right-Click Menu)

@MainActor
struct HomeworkPraiseArchiveOverlay: View {
    @ObservedObject var praiseService: HomeworkPraiseService
    @ObservedObject var dabingVoice: DabingVoiceController
    @ObservedObject var windowManager: XiaoyaWindowManager
    let accent: Color
    let onOpenFootprints: () -> Void
    let onClose: () -> Void

    var body: some View {
        let geometrySpec = windowManager.descriptor(for: XiaoyaBuiltInAppID.praiseArchive)?.geometry
            ?? XiaoyaWindowGeometrySpec(defaultWidth: 1020, defaultHeight: 680, minWidth: 760, minHeight: 520, allowsFullscreen: false, allowsMinimize: false)

        XiaoyaWindowShell(
            appId: XiaoyaBuiltInAppID.praiseArchive,
            title: "大饼通关日记",
            subtitle: praiseService.records.isEmpty
                ? "每天清空全部作业后，大饼都会在这里记下通关日记"
                : "共珍藏 \(praiseService.records.count) 篇通关日记",
            symbol: "sparkles",
            accent: accent,
            geometrySpec: geometrySpec,
            isFullscreen: false,
            usePaperStage: true,
            stagePadding: 20,
            savedRect: windowManager.savedFrames[XiaoyaBuiltInAppID.praiseArchive],
            onCommitRect: { rect in
                windowManager.commitFrame(rect, forAppId: XiaoyaBuiltInAppID.praiseArchive)
            },
            onCenterReset: {
                windowManager.centerAndResetFrame(forAppId: XiaoyaBuiltInAppID.praiseArchive)
            },
            onClose: onClose,
            headerTrailing: {
                Button(action: onOpenFootprints) {
                    Label("去成长看板", systemImage: "chart.bar.doc.horizontal")
                }
                .buttonStyle(XiaoyaGlassPillButtonStyle(accent: accent))
            },
            content: {
                ScrollView(.vertical, showsIndicators: false) {
                    HomeworkPraiseDiarySection(
                        praiseService: praiseService,
                        dabingVoice: dabingVoice,
                        accent: accent
                    )
                }
            }
        )
        .onExitCommand {
            onClose()
        }
    }
}
