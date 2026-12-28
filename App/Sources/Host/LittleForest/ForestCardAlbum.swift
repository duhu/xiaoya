import AppKit
import SwiftUI
import XiaoyaPlatform

extension PlatformLearningCards.Card {
    var progressUnit: String { ["002", "006"].contains(id) ? "格" : "天" }

    var subjectIcon: String {
        switch id {
        case "001": "book"
        case "002": "pencil.line"
        case "003": "plus.forwardslash.minus"
        case "004": "text.book.closed"
        case "005": "timer"
        case "006": "pencil.tip"
        case "007": "textformat.abc"
        case "008": "atom"
        case "009": "checkmark.circle"
        case "010": "calendar"
        case "011": "checkmark.seal"
        case "012": "bolt.circle"
        case "013": "sparkles"
        case "014": "trophy"
        default: "rectangle.stack"
        }
    }

    var practiceInstruction: String {
        if isManualOnly {
            if let minScore = requiredExamScore {
                return "每科考试达到 \(minScore) 分及以上，可手动发卡"
            }
            let cleaned = XiaoyaTextSanitizer.clean(description)
            if !cleaned.isEmpty { return cleaned }
        }
        switch id {
        case "001": return "读完计划里的一章"
        case "002": return "默写或重默一次"
        case "003": return "做完一份口算作业"
        case "004": return "听读或写一篇诗文"
        case "005": return "每日用时钟专注合计满 60 分钟"
        case "006": return "写完字，给自己打分"
        case "007": return "做英语作业或练 5 道词汇题"
        case "008": return "做完一份科学作业"
        case "009": return "改错词、练错字或重做错题"
        case "010": return "做完一项练习或作业"
        case "011": return "学校或在家默写全对，手动打卡"
        case "012": return "8 分钟内口算 100% 正确"
        case "013": return "按整洁标准完成语文作业"
        case "014": return "每科考试达到 \(requiredExamScore ?? 95) 分及以上"
        default: return XiaoyaTextSanitizer.clean(description)
        }
    }

    // Only the current round determines whether a bonus is available.
    var practiceDetails: String {
        if isManualOnly {
            let cleaned = XiaoyaTextSanitizer.clean(description)
            if !cleaned.isEmpty { return cleaned }
        }
        switch id {
        case "002": return "默写或重默至少一个词，完成后提交。"
        case "005": return "每日用专注时钟合计满 60 分钟记 1 天，作业折算时间不计。"
        case "006": return "写完字，给五项都打好分，再提交。"
        case "010": return "练习和普通作业都算，不用连续做。"
        case "011": return "包含学校默写和在家默写，全对即可手动发卡。"
        case "012": return "8 分钟内完成口算且 100% 正确率，即可手动发卡。"
        case "013": return "语文抄写一页、卷子阅读理解或同步一课少于 1 处涂改，或作文少于 3 处涂改，达标即可手动发卡。"
        case "014": return "每科考试达到 \(requiredExamScore ?? 95) 分及以上，达标即可手动发卡。"
        default: return XiaoyaTextSanitizer.clean(description)
        }
    }

    var bonusCondition: String? {
        guard round.bonus else { return nil }
        switch id {
        case "002": return "重默时改对旧错词"
        case "006": return "练字超过上个练字日的最终分"
        default: return nil
        }
    }
}

/// All progress and wallet values come from the same growth snapshot.
@MainActor
struct ForestCardAlbum: View {
    typealias Card = PlatformLearningCards.Card
    typealias ManualIssueHandler = (
        _ requestId: String,
        _ cardId: String,
        _ quantity: Int,
        _ reason: String?,
        _ note: String?,
        _ examSubject: String?,
        _ examScore: Double?
    ) async -> String?

    let album: PlatformLearningCards
    let accent: Color
    let isOffline: Bool
    var isIssuing: Bool = false
    @Binding var selection: String?
    var requestParentPin: ((@escaping @MainActor (Bool) -> Void) -> Void)? = nil
    var issueManualCard: ManualIssueHandler? = nil
    let showGifts: () -> Void
    let refresh: () async -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var refreshing = false
    @State private var showBalance = false
    @State private var showPractice = false
    @State private var issuingCard: Card? = nil

    private var accentInk: Color { XiaoyaAccentContrast(accent).onPaper }

    private var selected: Card? {
        if let card = album.catalog.first(where: { $0.id == selection }) { return card }
        return album.catalog.first(where: { $0.isLit }) ?? album.catalog.first
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            wallet
            XiaoyaHairlineDivider()
            if let selected {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: 20) {
                        detail(selected, width: 218).frame(width: 272)
                        collection(selected, rowInset: 18).frame(minWidth: 560)
                    }
                    HStack(alignment: .top, spacing: 14) {
                        detail(selected, width: 176).frame(width: 214)
                        collection(selected).frame(minWidth: 486)
                    }
                    VStack(spacing: 16) {
                        detail(selected, width: 194)
                        collection(selected)
                    }
                }
            }
        }
        .xiaoyaPaperCard(cornerRadius: 20, padding: 20)
        .sheet(item: $issuingCard) { card in
            ManualCardIssueSheet(
                card: card,
                album: album,
                accent: accent,
                onSubmit: { requestId, qty, reason, note, examSubject, examScore in
                    guard let issueManualCard else {
                        return "当前版本暂不支持桌面端直接发卡。"
                    }
                    return await issueManualCard(requestId, card.id, qty, reason, note, examSubject, examScore)
                }
            )
        }
    }

    private var wallet: some View {
        HStack(spacing: 22) {
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Text(isOffline ? "上次可用" : "可用")
                Text("\(album.wallet.available)")
                    .font(XiaoyaType.rounded(30, weight: .bold)).monospacedDigit()
                    .foregroundStyle(accentInk)
                Text("张卡")
            }
            .font(XiaoyaType.rounded(XiaoyaType.sectionTitle, weight: .medium))
            .accessibilityElement(children: .combine)
            Button("明细") { showBalance = true }
                .buttonStyle(XiaoyaGlassPillButtonStyle(accent: accent))
                .accessibilityLabel("查看卡片收支明细")
                .popover(isPresented: $showBalance) {
                    VStack(alignment: .leading, spacing: 16) {
                        XiaoyaSectionHeader(title: "我的卡片", symbol: "rectangle.stack", tint: accentInk)
                        HStack(spacing: 28) {
                            metric("共得到", album.wallet.earned)
                            metric("已锁定", album.wallet.locked)
                            metric("已用掉", album.wallet.spent)
                        }
                        Text("换完礼物，点亮的卡还在，进度也保留。")
                            .font(XiaoyaType.rounded(XiaoyaType.body))
                            .foregroundStyle(XiaoyaPalette.secondaryInk)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(width: 302, alignment: .leading)
                    .padding(20)
                }
            if album.wallet.locked > 0 {
                Label("已锁定 \(album.wallet.locked) 张", systemImage: "lock")
                    .font(XiaoyaType.rounded(XiaoyaType.body))
                    .foregroundStyle(XiaoyaPalette.secondaryInk)
            }
            Spacer(minLength: 0)
            Button {
                refreshing = true
                Task {
                    await refresh()
                    refreshing = false
                }
            } label: {
                Image(systemName: "arrow.clockwise").font(.system(size: 15, weight: .medium))
            }
            .buttonStyle(XiaoyaIconButtonStyle(size: 32, tint: XiaoyaPalette.secondaryInk, circular: true))
            .disabled(refreshing)
            .help("同步卡册")
            .accessibilityLabel("同步卡册")
            Button(action: showGifts) {
                Label("去礼物商城", systemImage: "gift")
            }
            .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent))
        }
        .foregroundStyle(XiaoyaPalette.ink)
    }

    private func metric(_ title: String, _ count: Int) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(XiaoyaType.rounded(XiaoyaType.subhead)).foregroundStyle(XiaoyaPalette.secondaryInk)
            Text("\(count) 张").font(XiaoyaType.rounded(XiaoyaType.sectionTitle, weight: .semibold)).monospacedDigit()
        }
    }

    private func detail(_ card: Card, width: CGFloat) -> some View {
        let manualActive = card.isManualOnly && album.isActive(card)
        return VStack(spacing: 10) {
            artwork(card, width: width)
                .id(card.id)
                .transition(.opacity)
            Text(card.practiceInstruction)
                .font(XiaoyaType.rounded(XiaoyaType.sectionTitle, weight: .medium))
                .multilineTextAlignment(.center)
                .foregroundStyle(XiaoyaPalette.ink)
                .fixedSize(horizontal: false, vertical: true)
            Button { showPractice = true } label: {
                HStack(spacing: 7) {
                    Text(awardDescription(card))
                        .font(XiaoyaType.rounded(XiaoyaType.sectionTitle, weight: .bold))
                    Image(systemName: "info.circle").font(.system(size: 15, weight: .medium))
                }
                .foregroundStyle(album.isActive(card) ? accentInk : XiaoyaPalette.secondaryInk)
                .padding(.horizontal, 8)
                .frame(minHeight: 32)
            }
            .buttonStyle(XiaoyaMenuRowButtonStyle(accent: accent, baseFillOpacity: 0))
            .accessibilityLabel("\(XiaoyaTextSanitizer.clean(card.name))，\(awardDescription(card))")
            .accessibilityHint("查看集卡条件和奖励")
            .popover(isPresented: $showPractice) { practiceDetails(card) }

            if card.isManualOnly {
                if manualActive {
                    Button {
                        beginManualIssue(for: card)
                    } label: {
                        Label("达标发卡", systemImage: "sparkles")
                            .font(XiaoyaType.rounded(15, weight: .bold))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent))
                    .disabled(isOffline || isIssuing || requestParentPin == nil || issueManualCard == nil)
                    .help(isOffline ? "连接家庭后台后才能手动发卡" : "家长输入 PIN 验证后，即可自定义张数并触发炫酷发卡仪式")
                    .padding(.top, 2)
                } else {
                    XiaoyaStatusBadge(text: "家长已暂停手动发卡", symbol: "pause.circle", tint: XiaoyaPalette.secondaryInk)
                        .padding(.top, 2)
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func beginManualIssue(for card: Card) {
        guard !isOffline, !isIssuing, let requestParentPin else { return }
        requestParentPin { granted in
            guard granted else { return }
            issuingCard = card
        }
    }

    private func awardDescription(_ card: Card) -> String {
        if card.isManualOnly {
            guard album.isActive(card) else { return "已暂停手动发卡" }
            let defaultQty = max(1, card.round.qty)
            return card.isLit ? "已得 \(card.earned) 张 · 可手动发卡" : "达标可发 \(defaultQty) 张"
        }
        guard album.isActive(card) else { return "已暂停，进度保留" }
        let remaining = "还差 \(card.remaining) \(card.progressUnit)"
        return card.isLit ? "\(remaining)得 \(card.round.qty) 张" : "\(remaining)就点亮"
    }

    private func practiceDetails(_ card: Card) -> some View {
        let defaultQty = max(1, card.round.qty)
        return VStack(alignment: .leading, spacing: 13) {
            XiaoyaSectionHeader(title: XiaoyaTextSanitizer.clean(card.name), symbol: card.subjectIcon,
                                trailingText: "已得到 \(card.earned) 张", tint: accentInk)
            XiaoyaHairlineDivider()
            if card.isManualOnly {
                Text(card.practiceDetails)
                if album.isActive(card) {
                    Text("家长验证 PIN 后可在「我的卡册」直接触发发卡，默认每次 \(defaultQty) 张（支持自定义张数）。")
                        .foregroundStyle(accentInk)
                } else {
                    Text("这张卡的手动发卡规则已在后台暂停，已有记录与图鉴保留。")
                }
            } else if album.isActive(card) {
                Text(card.practiceDetails)
                Text("每天记一次。攒满 \(card.round.goal) \(card.progressUnit)得 \(card.round.qty) 张。")
                if let condition = card.bonusCondition {
                    Text(card.bonusUsed ? "这轮已经多记了 1 格。" : "\(condition)，能多记 1 格。每轮一次。")
                        .foregroundStyle(accentInk)
                }
            } else {
                Text("这张卡暂停了，之前攒的进度还在。")
            }
        }
        .font(XiaoyaType.rounded(XiaoyaType.body))
        .foregroundStyle(XiaoyaPalette.secondaryInk)
        .lineSpacing(4)
        .frame(width: 294, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .padding(20)
    }

    private func collection(_ selected: Card, rowInset: CGFloat = 12) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text("星芽守护兽")
                    .font(XiaoyaType.rounded(XiaoyaType.cardTitle, weight: .bold))
                    .foregroundStyle(XiaoyaPalette.ink)
                Spacer()
                Text("已点亮 \(album.catalog.filter(\.isLit).count) / \(album.catalog.count) 种")
                    .font(XiaoyaType.rounded(XiaoyaType.body, weight: .semibold))
                    .foregroundStyle(accentInk)
            }
            // Two columns keep all guardian subjects visible cleanly.
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 28), GridItem(.flexible())], spacing: 0) {
                ForEach(Array(album.catalog.enumerated()), id: \.element.id) { index, card in
                    let current = selected.id == card.id
                    VStack(spacing: 0) {
                        if index >= 2 { XiaoyaHairlineDivider() }
                        Button {
                            withAnimation(XiaoyaMotion.resolve(XiaoyaMotion.micro, reduceMotion: reduceMotion)) {
                                selection = card.id
                            }
                        } label: {
                            row(card, selected: current)
                                .padding(.vertical, rowInset)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(XiaoyaMenuRowButtonStyle(accent: accent, baseFillOpacity: 0, subtleHover: true))
                        .accessibilityAddTraits(current ? .isSelected : [])
                    }
                }
            }
        }
    }

    private func row(_ card: Card, selected: Bool) -> some View {
        let manual = card.isManualOnly
        let active = album.isActive(card)
        let status = card.isLit ? "累计 \(card.earned) 张" : "未点亮"
        let subject = XiaoyaTextSanitizer.clean(card.subject)
        let defaultQty = max(1, card.round.qty)
        let progress = manual
            ? (card.isLit ? "已得 \(card.earned) 张" : (active ? "可手动发 \(defaultQty) 张" : "已暂停"))
            : "\(card.points) / \(card.round.goal) \(card.progressUnit)"
        let trackValue = manual ? Double(card.isLit ? 1 : 0) : Double(card.points)
        let trackTotal = manual ? 1.0 : Double(max(1, card.round.goal))
        return HStack(spacing: 12) {
            Capsule()
                .fill(selected ? accent : Color.clear)
                .frame(width: 3, height: 38)
            VStack(alignment: .leading, spacing: 11) {
                HStack(spacing: 8) {
                    Image(systemName: card.subjectIcon)
                        .font(.system(size: 15, weight: .medium))
                        .frame(width: 19)
                    Text(subject)
                        .font(XiaoyaType.rounded(XiaoyaType.cardTitle, weight: selected ? .bold : .semibold))
                    if !active || !card.isLit {
                        Text(active ? "未点亮" : "暂停")
                            .font(XiaoyaType.rounded(XiaoyaType.subhead))
                            .foregroundStyle(XiaoyaPalette.secondaryInk)
                    }
                    Spacer(minLength: 2)
                    Text(progress)
                        .monospacedDigit()
                        .font(XiaoyaType.rounded(XiaoyaType.body, weight: .medium))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                        .fixedSize()
                }
                XiaoyaProgressTrack(value: trackValue, total: trackTotal,
                                    accent: active ? accent : XiaoyaPalette.secondaryInk, height: 5)
            }
        }
        .foregroundStyle(selected ? accentInk : XiaoyaPalette.ink)
        .padding(.trailing, 9)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(subject)，\(XiaoyaTextSanitizer.clean(card.name))")
        .accessibilityValue("\(manual ? "手动发卡，" : "")\(active ? "" : "暂停，")\(status)，\(progress)")
    }

    @ViewBuilder
    private func artwork(_ card: Card, width: CGFloat) -> some View {
        if let image = Self.image(for: card.id) {
            Image(nsImage: image)
                .resizable().interpolation(.high).scaledToFit()
                .frame(width: width, height: width * 1.5)
                .clipShape(RoundedRectangle(cornerRadius: width * 0.055, style: .continuous))
                .accessibilityHidden(true)
        } else {
            Image(systemName: "rectangle.stack")
                .font(.system(size: 16)).foregroundStyle(accentInk)
                .frame(width: width, height: width * 1.5)
                .accessibilityHidden(true)
        }
    }

    static func image(for cardId: String) -> NSImage? {
        images[cardId]
    }

    private static let images: [String: NSImage] = {
        var result: [String: NSImage] = [:]
        if let urls = Bundle.main.urls(forResourcesWithExtension: "webp", subdirectory: "GrowthCards") {
            for url in urls {
                let id = url.deletingPathExtension().lastPathComponent
                if let img = NSImage(contentsOf: url) {
                    result[id] = img
                }
            }
        }
        return result
    }()
}

// MARK: - Foreground Manual Card Issue Ceremony Setup Sheet

@MainActor
private struct ManualCardIssueSheet: View {
    typealias Card = PlatformLearningCards.Card

    let card: Card
    let album: PlatformLearningCards
    let accent: Color
    let onSubmit: (
        _ requestId: String,
        _ quantity: Int,
        _ reason: String?,
        _ note: String?,
        _ examSubject: String?,
        _ examScore: Double?
    ) async -> String?

    @Environment(\.dismiss) private var dismiss

    @State private var quantity: Int
    @State private var selectedExamSubject: String = "数学"
    @State private var customExamSubject: String = ""
    @State private var scoreText: String = ""
    @State private var noteText: String = ""
    @State private var requestId: String = Self.makeRequestId()
    @State private var submitting = false
    @State private var errorMessage: String? = nil

    private static let presetSubjects = ["语文", "数学", "英语", "科学", "其他"]

    private var accentInk: Color { XiaoyaAccentContrast(accent).onPaper }
    private var minScore: Int? { card.requiredExamScore }

    init(
        card: Card,
        album: PlatformLearningCards,
        accent: Color,
        onSubmit: @escaping (String, Int, String?, String?, String?, Double?) async -> String?
    ) {
        self.card = card
        self.album = album
        self.accent = accent
        self.onSubmit = onSubmit
        self._quantity = State(initialValue: min(99, max(1, card.round.qty)))
    }

    private var effectiveExamSubject: String {
        if selectedExamSubject == "其他" {
            return customExamSubject.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return selectedExamSubject
    }

    private var parsedScore: Double? {
        let trimmed = scoreText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let value = Double(trimmed), value.isFinite else { return nil }
        return value
    }

    private var quickScoreOptions: [Int] {
        guard let minScore else { return [] }
        var values: [Int] = []
        if minScore <= 95 {
            values = [minScore, 96, 98, 99, 100]
        } else if minScore < 100 {
            values = [minScore, min(100, minScore + 1), min(100, minScore + 2), 100]
        } else {
            values = [minScore, min(150, minScore + 5), min(150, minScore + 10)]
        }
        var seen = Set<Int>()
        return values.filter { $0 >= minScore && $0 <= 150 && seen.insert($0).inserted }
    }

    private var quickQuantityOptions: [Int] {
        let defaultQty = min(99, max(1, card.round.qty))
        var set = Set([1, 2, 3, 5, defaultQty])
        set = set.filter { (1...99).contains($0) }
        return set.sorted()
    }

    private var scoreValidationError: String? {
        guard let minScore else { return nil }
        if effectiveExamSubject.isEmpty {
            return "请填写考试科目名称。"
        }
        guard let score = parsedScore else {
            return "请输入本次考试成绩（需满 \(minScore) 分）。"
        }
        if score < 0 || score > 150 {
            return "考试成绩需在 0 至 150 分之间。"
        }
        if score < Double(minScore) {
            return "还差一点点：需达到 \(minScore) 分及以上才可发放「\(XiaoyaTextSanitizer.clean(card.subject))」卡。"
        }
        return nil
    }

    private var canSubmit: Bool {
        !submitting && (1...99).contains(quantity) && scoreValidationError == nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            headerSection
            XiaoyaHairlineDivider()

            if let minScore {
                examSection(minScore: minScore)
            }

            quantitySection
            noteSection

            if let errorMessage {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 14, weight: .semibold))
                    Text(errorMessage)
                        .font(XiaoyaType.rounded(13.5, weight: .medium))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .foregroundStyle(Color(red: 0.78, green: 0.24, blue: 0.16))
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.red.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }

            XiaoyaHairlineDivider()
            footerActions
        }
        .padding(24)
        .frame(width: 520)
        .background(XiaoyaPalette.cardSurface)
        .onChange(of: quantity) { _, _ in resetRequestIdentity() }
        .onChange(of: selectedExamSubject) { _, _ in resetRequestIdentity() }
        .onChange(of: customExamSubject) { _, _ in resetRequestIdentity() }
        .onChange(of: scoreText) { _, _ in resetRequestIdentity() }
        .onChange(of: noteText) { _, _ in resetRequestIdentity() }
    }

    private var headerSection: some View {
        HStack(alignment: .center, spacing: 16) {
            if let img = ForestCardAlbum.image(for: card.id) {
                Image(nsImage: img)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .frame(width: 58, height: 87)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .shadow(color: .black.opacity(0.14), radius: 8, y: 4)
            }
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Text("\(XiaoyaTextSanitizer.clean(card.subject)) · \(XiaoyaTextSanitizer.clean(card.name))")
                        .font(XiaoyaType.rounded(20, weight: .bold))
                        .foregroundStyle(XiaoyaPalette.ink)
                    XiaoyaStatusBadge(text: "家长已验证", symbol: "checkmark.shield.fill", tint: Color(red: 0.15, green: 0.56, blue: 0.36))
                }
                Text(card.practiceDetails)
                    .font(XiaoyaType.rounded(13.5))
                    .foregroundStyle(XiaoyaPalette.secondaryInk)
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
    }

    private func examSection(minScore: Int) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("考试科目与成绩")
                .font(XiaoyaType.rounded(15, weight: .bold))
                .foregroundStyle(XiaoyaPalette.ink)

            HStack(spacing: 8) {
                ForEach(Self.presetSubjects, id: \.self) { subject in
                    let active = selectedExamSubject == subject
                    Button(subject) {
                        selectedExamSubject = subject
                    }
                    .font(XiaoyaType.rounded(14, weight: active ? .bold : .medium))
                    .foregroundStyle(active ? Color.white : XiaoyaPalette.ink)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(
                        active ? accent : XiaoyaPalette.subtleSurface,
                        in: Capsule()
                    )
                    .buttonStyle(.plain)
                }
            }

            if selectedExamSubject == "其他" {
                TextField("请输入科目名称（例如：道法、音乐）", text: $customExamSubject)
                    .textFieldStyle(.roundedBorder)
                    .font(XiaoyaType.rounded(14))
            }

            HStack(spacing: 12) {
                HStack(spacing: 6) {
                    Text("成绩")
                        .font(XiaoyaType.rounded(14, weight: .semibold))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                    TextField("例如 \(max(minScore, 98))", text: $scoreText)
                        .textFieldStyle(.roundedBorder)
                        .font(XiaoyaType.rounded(18, weight: .bold))
                        .monospacedDigit()
                        .frame(width: 96)
                    Text("分")
                        .font(XiaoyaType.rounded(14, weight: .semibold))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                }

                Spacer(minLength: 4)

                HStack(spacing: 6) {
                    ForEach(quickScoreOptions, id: \.self) { score in
                        let selected = parsedScore == Double(score)
                        Button("\(score)") {
                            scoreText = "\(score)"
                        }
                        .font(XiaoyaType.rounded(13.5, weight: selected ? .bold : .medium))
                        .monospacedDigit()
                        .foregroundStyle(selected ? accentInk : XiaoyaPalette.secondaryInk)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(
                            selected ? accent.opacity(0.16) : XiaoyaPalette.subtleSurface,
                            in: Capsule()
                        )
                        .buttonStyle(.plain)
                    }
                }
            }

            if let score = parsedScore {
                let passed = score >= Double(minScore) && score <= 150
                HStack(spacing: 6) {
                    Image(systemName: passed ? "checkmark.seal.fill" : "info.circle.fill")
                        .font(.system(size: 14, weight: .semibold))
                    Text(passed ? "太棒了！已达到 \(minScore) 分达标线，准备召唤状元锦鲤！" : "成绩需达到 \(minScore) 分及以上才可发卡。")
                        .font(XiaoyaType.rounded(13.5, weight: .semibold))
                }
                .foregroundStyle(passed ? Color(red: 0.14, green: 0.56, blue: 0.35) : Color(red: 0.78, green: 0.44, blue: 0.08))
            }
        }
        .padding(14)
        .background(XiaoyaPalette.subtleSurface.opacity(0.65), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private var quantitySection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("本次发卡数量")
                    .font(XiaoyaType.rounded(15, weight: .bold))
                    .foregroundStyle(XiaoyaPalette.ink)
                Spacer()
                Text("发放后可用：\(album.wallet.available) → \(album.wallet.available + quantity) 张")
                    .font(XiaoyaType.rounded(13.5, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(accentInk)
            }

            HStack(spacing: 14) {
                HStack(spacing: 10) {
                    Button {
                        if quantity > 1 { quantity -= 1 }
                    } label: {
                        Image(systemName: "minus")
                            .font(.system(size: 15, weight: .bold))
                            .frame(width: 34, height: 34)
                    }
                    .buttonStyle(XiaoyaIconButtonStyle(size: 34, tint: XiaoyaPalette.ink, circular: true))
                    .disabled(quantity <= 1)

                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text("\(quantity)")
                            .font(XiaoyaType.rounded(28, weight: .bold))
                            .monospacedDigit()
                            .foregroundStyle(accentInk)
                            .frame(minWidth: 38)
                        Text("张")
                            .font(XiaoyaType.rounded(15, weight: .semibold))
                            .foregroundStyle(XiaoyaPalette.secondaryInk)
                    }

                    Button {
                        if quantity < 99 { quantity += 1 }
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 15, weight: .bold))
                            .frame(width: 34, height: 34)
                    }
                    .buttonStyle(XiaoyaIconButtonStyle(size: 34, tint: XiaoyaPalette.ink, circular: true))
                    .disabled(quantity >= 99)
                }

                Spacer(minLength: 8)

                HStack(spacing: 6) {
                    ForEach(quickQuantityOptions, id: \.self) { count in
                        let active = quantity == count
                        Button("\(count) 张") {
                            quantity = count
                        }
                        .font(XiaoyaType.rounded(13.5, weight: active ? .bold : .medium))
                        .monospacedDigit()
                        .foregroundStyle(active ? Color.white : XiaoyaPalette.secondaryInk)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6)
                        .background(active ? accent : XiaoyaPalette.subtleSurface, in: Capsule())
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private var noteSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(minScore != nil ? "鼓励备注（选填）" : "发卡说明 / 备注（选填）")
                .font(XiaoyaType.rounded(14, weight: .semibold))
                .foregroundStyle(XiaoyaPalette.secondaryInk)
            TextField(
                minScore != nil ? "例如：单元测验全班前三、仔细检查零失误" : "例如：今天学校默写全对，特别认真",
                text: $noteText
            )
            .textFieldStyle(.roundedBorder)
            .font(XiaoyaType.rounded(14))
        }
    }

    private var footerActions: some View {
        HStack(spacing: 12) {
            Button("取消") {
                dismiss()
            }
            .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent))
            .disabled(submitting)

            Spacer()

            Button {
                submitIssue()
            } label: {
                HStack(spacing: 7) {
                    if submitting {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Image(systemName: "sparkles")
                            .font(.system(size: 15, weight: .bold))
                    }
                    Text(submitting ? "正在召唤守护兽..." : "揭晓守护兽卡（+\(quantity) 张）")
                        .font(XiaoyaType.rounded(15.5, weight: .bold))
                }
                .padding(.horizontal, 6)
            }
            .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent))
            .disabled(!canSubmit)
        }
    }

    private func resetRequestIdentity() {
        errorMessage = nil
        requestId = Self.makeRequestId()
    }

    private func submitIssue() {
        guard canSubmit else { return }
        submitting = true
        errorMessage = nil
        let currentRequestId = requestId
        let trimmedNote = noteText.trimmingCharacters(in: .whitespacesAndNewlines)
        let subjectToSend = minScore != nil ? effectiveExamSubject : nil
        let scoreToSend = minScore != nil ? parsedScore : nil
        Task {
            let err = await onSubmit(
                currentRequestId,
                quantity,
                nil,
                trimmedNote.isEmpty ? nil : trimmedNote,
                subjectToSend,
                scoreToSend
            )
            submitting = false
            if let err {
                errorMessage = err
            } else {
                dismiss()
            }
        }
    }

    private static func makeRequestId() -> String {
        UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
    }
}
