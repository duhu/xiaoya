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
        default: "rectangle.stack"
        }
    }

    var practiceInstruction: String {
        switch id {
        case "001": "读完计划里的一章"
        case "002": "默写或重默一次"
        case "003": "做完一份口算作业"
        case "004": "听读或写一篇诗文"
        case "005": "每日用时钟专注合计满 60 分钟"
        case "006": "写完字，给自己打分"
        case "007": "做英语作业或练 5 道词汇题"
        case "008": "做完一份科学作业"
        case "009": "改错词、练错字或重做错题"
        case "010": "做完一项练习或作业"
        case "011": "学校或在家默写全对，手动打卡"
        case "012": "8 分钟内口算 100% 正确"
        case "013": "按整洁标准完成语文作业"
        default: XiaoyaTextSanitizer.clean(description)
        }
    }

    // Only the current round determines whether a bonus is available.
    var practiceDetails: String {
        switch id {
        case "002": "默写或重默至少一个词，完成后提交。"
        case "005": "每日用专注时钟合计满 60 分钟记 1 天，作业折算时间不计。"
        case "006": "写完字，给五项都打好分，再提交。"
        case "010": "练习和普通作业都算，不用连续做。"
        case "011": "包含学校默写和在家默写，全对即可由家长手动发 1 张。"
        case "012": "8 分钟内完成口算且 100% 正确率，即可由家长手动发 1 张。"
        case "013": "满足以下任意一项即可由家长手动发 1 张：\n• 语文抄写一页，少于 1 处涂改\n• 卷子阅读理解，少于 1 处涂改\n• 作文，少于 3 处涂改\n• 同步一课，少于 1 处涂改"
        default: XiaoyaTextSanitizer.clean(description)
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

    let album: PlatformLearningCards
    let accent: Color
    let isOffline: Bool
    @Binding var selection: String?
    let showGifts: () -> Void
    let refresh: () async -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var refreshing = false
    @State private var showBalance = false
    @State private var showPractice = false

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
        VStack(spacing: 9) {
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
                .foregroundStyle((card.isManualOnly || album.isActive(card)) ? accentInk : XiaoyaPalette.secondaryInk)
                .padding(.horizontal, 8)
                .frame(minHeight: 32)
            }
            .buttonStyle(XiaoyaMenuRowButtonStyle(accent: accent, baseFillOpacity: 0))
            .accessibilityLabel("\(XiaoyaTextSanitizer.clean(card.name))，\(awardDescription(card))")
            .accessibilityHint("查看集卡条件和奖励")
            .popover(isPresented: $showPractice) { practiceDetails(card) }
        }
        .frame(maxWidth: .infinity)
    }

    private func awardDescription(_ card: Card) -> String {
        if card.isManualOnly {
            return card.isLit ? "已得 \(card.earned) 张 · 手动发卡" : "达标由家长发 1 张"
        }
        guard album.isActive(card) else { return "已暂停，进度保留" }
        let remaining = "还差 \(card.remaining) \(card.progressUnit)"
        return card.isLit ? "\(remaining)得 \(card.round.qty) 张" : "\(remaining)就点亮"
    }

    private func practiceDetails(_ card: Card) -> some View {
        VStack(alignment: .leading, spacing: 13) {
            XiaoyaSectionHeader(title: XiaoyaTextSanitizer.clean(card.name), symbol: card.subjectIcon,
                                trailingText: "已得到 \(card.earned) 张", tint: accentInk)
            XiaoyaHairlineDivider()
            if card.isManualOnly {
                Text(card.practiceDetails)
                Text("这张卡暂由家长核对后手动发放，每次达标得 1 张。")
                    .foregroundStyle(accentInk)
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
        .frame(width: 286, alignment: .leading)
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
            // Two columns keep all ten subjects visible. Only the selected card displays artwork.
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
        let active = manual || album.isActive(card)
        let status = card.isLit ? "累计 \(card.earned) 张" : "未点亮"
        let subject = XiaoyaTextSanitizer.clean(card.subject)
        let progress = manual
            ? (card.isLit ? "已得 \(card.earned) 张" : "手动发 1 张")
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
        .accessibilityValue("\(manual ? "手动发卡，" : (active ? "" : "暂停，"))\(status)，\(progress)")
    }

    @ViewBuilder
    private func artwork(_ card: Card, width: CGFloat) -> some View {
        if let image = Self.images[card.id] {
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
