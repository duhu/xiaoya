import SwiftUI
import XiaoyaPlatform
import XiaoyaUI

// MARK: - Cover Palette & Physical Book Thumbnail

enum EnglishWordbookCoverPalette {
    struct Swatch: Identifiable {
        let hex: String
        let label: String
        var id: String { hex }
        var color: Color { EnglishWordbookCoverPalette.color(fromHex: hex) }
    }

    static let swatches: [Swatch] = [
        Swatch(hex: "#256C55", label: "森林绿"),
        Swatch(hex: "#2466A8", label: "钴海蓝"),
        Swatch(hex: "#375896", label: "靛青蓝"),
        Swatch(hex: "#2E8275", label: "青黛绿"),
        Swatch(hex: "#3B7C6E", label: "鼠尾草"),
        Swatch(hex: "#3D6B82", label: "灰钢蓝"),
        Swatch(hex: "#4C5C78", label: "深海军"),
        Swatch(hex: "#5E4B8B", label: "梅子紫"),
        Swatch(hex: "#A65E2E", label: "暖琥珀"),
        Swatch(hex: "#99483B", label: "砖陶红"),
        Swatch(hex: "#536275", label: "青石板"),
        Swatch(hex: "#7A4966", label: "浆果紫"),
    ]

    static func color(for wb: EnglishWordbookSummary) -> Color {
        if let hex = wb.coverColor?.trimmingCharacters(in: .whitespacesAndNewlines),
           hex.count == 7, hex.hasPrefix("#") {
            return color(fromHex: hex)
        }
        switch wb.code.uppercased() {
        case "PU5": return color(fromHex: "#256C55")
        case "PET": return color(fromHex: "#2466A8")
        case "KET": return color(fromHex: "#375896")
        case "PEP": return color(fromHex: "#3B7C6E")
        case "FCE": return color(fromHex: "#5E4B8B")
        case "ZK": return color(fromHex: "#A65E2E")
        case "GK": return color(fromHex: "#99483B")
        default: return color(fromHex: wb.isCustomBook ? "#2E8275" : "#3D6B82")
        }
    }

    static func color(fromHex hex: String) -> Color {
        let cleaned = hex.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "#", with: "")
        guard cleaned.count == 6, let value = UInt64(cleaned, radix: 16) else {
            return Color(red: 0.18, green: 0.51, blue: 0.46)
        }
        let r = Double((value >> 16) & 0xFF) / 255.0
        let g = Double((value >> 8) & 0xFF) / 255.0
        let b = Double(value & 0xFF) / 255.0
        return Color(red: r, green: g, blue: b)
    }
}

struct EnglishWordbookMiniCover: View {
    let book: EnglishWordbookSummary
    var compact: Bool = false

    private var coverColor: Color {
        EnglishWordbookCoverPalette.color(for: book)
    }

    var body: some View {
        let width: CGFloat = compact ? 38 : 64
        let height: CGFloat = compact ? 50 : 86
        let spineWidth: CGFloat = compact ? 4.5 : 7
        ZStack(alignment: .leading) {
            UnevenRoundedRectangle(
                topLeadingRadius: compact ? 3 : 4,
                bottomLeadingRadius: compact ? 3 : 4,
                bottomTrailingRadius: compact ? 6 : 9,
                topTrailingRadius: compact ? 6 : 9,
                style: .continuous
            )
            .fill(coverColor)

            UnevenRoundedRectangle(
                topLeadingRadius: compact ? 3 : 4,
                bottomLeadingRadius: compact ? 3 : 4,
                bottomTrailingRadius: 0,
                topTrailingRadius: 0,
                style: .continuous
            )
            .fill(Color.black.opacity(0.18))
            .frame(width: spineWidth)

            VStack(alignment: .leading, spacing: 0) {
                Text(book.shortLevelLabel)
                    .font(XiaoyaType.rounded(XiaoyaType.floor, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.9))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Spacer(minLength: 2)
                Text(book.shortCoverBadge)
                    .font(XiaoyaType.rounded(compact ? XiaoyaType.floor : 15, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                if !compact {
                    Spacer(minLength: 2)
                    let unitCount = book.units?.count ?? 0
                    Text(unitCount > 0 ? "\(unitCount) 单元" : "自建词本")
                        .font(XiaoyaType.rounded(XiaoyaType.floor, weight: .medium))
                        .foregroundStyle(.white.opacity(0.85))
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
            }
            .padding(.leading, spineWidth + (compact ? 3 : 6))
            .padding(.trailing, compact ? 3 : 6)
            .padding(.vertical, compact ? 5 : 8)
        }
        .frame(width: width, height: height)
        .shadow(color: Color.black.opacity(0.12), radius: compact ? 2 : 5, y: compact ? 1 : 3)
    }
}

// MARK: - Integrated Compact Shelf Strip (Replaces Cramped Top Pill Bar)

struct EnglishWordbookShelfStrip: View {
    @ObservedObject var controller: EnglishStudyController
    let accent: Color
    let onOpenFullShelf: () -> Void
    let onCreateBook: () -> Void

    private var visibleBooks: [EnglishWordbookSummary] {
        controller.visibleWordbooks
    }

    private var displayedStripBooks: [EnglishWordbookSummary] {
        if visibleBooks.count <= 6 {
            return visibleBooks
        }
        var picked = Array(visibleBooks.prefix(5))
        if let active = controller.activeWordbook,
           !active.effectiveIsHidden,
           !picked.contains(where: { $0.id == active.id }) {
            picked[picked.count - 1] = active
        }
        return picked
    }

    private var overflowCount: Int {
        max(0, visibleBooks.count - displayedStripBooks.count)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                HStack(spacing: 7) {
                    Text("我的常用书架")
                        .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                    if !controller.pinnedWordbooks.isEmpty {
                        Text("置顶优先")
                            .font(XiaoyaType.rounded(XiaoyaType.floor, weight: .semibold))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .foregroundStyle(Color(red: 0.55, green: 0.35, blue: 0.03))
                            .background(Color(red: 0.99, green: 0.95, blue: 0.88), in: Capsule())
                    }
                    if !controller.hiddenWordbooks.isEmpty {
                        Text("已隐藏 \(controller.hiddenWordbooks.count) 本不常用词库")
                            .font(XiaoyaType.rounded(XiaoyaType.floor, weight: .medium))
                            .foregroundStyle(XiaoyaPalette.tertiaryInk)
                    }
                }

                Spacer(minLength: 8)

                HStack(spacing: 6) {
                    personalQuickChip(
                        key: "WRONG",
                        title: "错题本",
                        count: controller.mistakeWords.count,
                        tint: Color(red: 0.71, green: 0.24, blue: 0.22)
                    )
                    personalQuickChip(
                        key: "LOOKUP",
                        title: "查词本",
                        count: controller.lookupWordCount,
                        tint: Color(red: 0.11, green: 0.42, blue: 0.71)
                    )
                    if controller.customWordCount > 0 {
                        personalQuickChip(
                            key: "CUSTOM",
                            title: "自定义",
                            count: controller.customWordCount,
                            tint: XiaoyaAccentContrast(accent).onPaper
                        )
                    }

                    Button(action: onCreateBook) {
                        Label("新建词书", systemImage: "book.closed.fill")
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))

                    Button(action: onOpenFullShelf) {
                        Label("展开书架 (\(visibleBooks.count))", systemImage: "square.grid.2x2")
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                }
            }

            if !displayedStripBooks.isEmpty {
                HStack(spacing: 10) {
                    ForEach(displayedStripBooks) { wb in
                        stripBookCard(wb)
                    }
                    if overflowCount > 0 {
                        Button(action: onOpenFullShelf) {
                            VStack(spacing: 4) {
                                Image(systemName: "books.vertical")
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundStyle(XiaoyaAccentContrast(accent).onPaper)
                                Text("还有 \(overflowCount) 本")
                                    .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                                    .foregroundStyle(XiaoyaPalette.ink)
                                Text("打开全部书架")
                                    .font(XiaoyaType.rounded(XiaoyaType.floor))
                                    .foregroundStyle(XiaoyaPalette.secondaryInk)
                            }
                            .frame(width: 112, height: 68)
                            .background(XiaoyaPalette.cardSurface, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 13, style: .continuous)
                                    .strokeBorder(XiaoyaPalette.strongHairline, style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                            )
                        }
                        .buttonStyle(WordbankHoverButtonStyle())
                    }
                }
            } else {
                HStack(spacing: 10) {
                    Text("当前没有启用的词书，可以新建一本自定义词书或打开书架恢复已隐藏的词库。")
                        .font(XiaoyaType.rounded(XiaoyaType.caption))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                    Spacer()
                    Button("打开书架管理", action: onOpenFullShelf)
                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .background(XiaoyaPalette.cardSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(XiaoyaPalette.hairline, lineWidth: 1)
                )
            }
        }
    }

    private func personalQuickChip(key: String, title: String, count: Int, tint: Color) -> some View {
        let active = controller.selectedCatalogKey == key
        return Button {
            controller.selectCatalog(key)
        } label: {
            HStack(spacing: 5) {
                Text(title)
                    .font(XiaoyaType.rounded(XiaoyaType.caption, weight: active ? .bold : .semibold))
                Text("\(count)")
                    .font(XiaoyaType.rounded(XiaoyaType.floor, weight: .semibold))
                    .monospacedDigit()
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .foregroundStyle(active ? tint : XiaoyaPalette.secondaryInk)
            .background(active ? tint.opacity(0.13) : XiaoyaPalette.cardSurface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(active ? tint.opacity(0.45) : XiaoyaPalette.hairline, lineWidth: 1)
            )
        }
        .buttonStyle(WordbankHoverButtonStyle())
    }

    private func stripBookCard(_ wb: EnglishWordbookSummary) -> some View {
        let active = controller.selectedCatalogKey == "BOOK:\(wb.id)"
        let coverColor = EnglishWordbookCoverPalette.color(for: wb)
        let pct = Int((wb.masteryRatio * 100).rounded())
        return Button {
            controller.selectCatalog("BOOK:\(wb.id)")
        } label: {
            HStack(spacing: 10) {
                EnglishWordbookMiniCover(book: wb, compact: true)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 4) {
                        if wb.effectiveIsPinned {
                            Image(systemName: "star.fill")
                                .font(.system(size: 13))
                                .foregroundStyle(Color(red: 0.78, green: 0.53, blue: 0.10))
                        }
                        Text(wb.title)
                            .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .bold))
                            .foregroundStyle(XiaoyaPalette.ink)
                            .lineLimit(1)
                    }
                    HStack(spacing: 6) {
                        Text("\(wb.wordCount) 词")
                            .font(XiaoyaType.rounded(XiaoyaType.floor, weight: .medium))
                            .monospacedDigit()
                            .foregroundStyle(XiaoyaPalette.secondaryInk)
                        Spacer(minLength: 2)
                        Text("\(pct)%")
                            .font(XiaoyaType.rounded(XiaoyaType.floor, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(XiaoyaAccentContrast(accent).onPaper)
                    }
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule()
                                .fill(XiaoyaPalette.subtleSurface)
                            Capsule()
                                .fill(coverColor)
                                .frame(width: max(0, geo.size.width * wb.masteryRatio))
                        }
                    }
                    .frame(height: 4)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity, minHeight: 68, alignment: .leading)
            .background(active ? accent.opacity(0.09) : XiaoyaPalette.cardSurface, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .strokeBorder(active ? accent.opacity(0.7) : XiaoyaPalette.hairline, lineWidth: active ? 1.5 : 1)
            )
            .shadow(color: active ? accent.opacity(0.10) : Color.black.opacity(0.025), radius: active ? 6 : 2, y: 2)
        }
        .buttonStyle(WordbankHoverButtonStyle())
    }
}

// MARK: - Expandable Full Bookshelf View (with Parent Maintenance Controls)

struct EnglishWordbookFullShelfView: View {
    @ObservedObject var controller: EnglishStudyController
    let accent: Color
    let onCloseShelf: () -> Void
    let onCreateBook: () -> Void
    let onEditBook: (EnglishWordbookSummary) -> Void
    let onManageCategories: () -> Void
    let onAddWordsToBook: (EnglishWordbookSummary) -> Void

    @State private var selectedCategoryId: String = "all"
    @State private var isOrganizingShelf: Bool = false
    @State private var showHiddenBooks: Bool = false

    private var visibleBooks: [EnglishWordbookSummary] {
        controller.visibleWordbooks
    }

    private var filteredVisible: [EnglishWordbookSummary] {
        if selectedCategoryId == "all" { return visibleBooks }
        return visibleBooks.filter { $0.categoryId == selectedCategoryId }
    }

    private var pinnedBooks: [EnglishWordbookSummary] {
        filteredVisible.filter(\.effectiveIsPinned)
    }

    private var otherBooks: [EnglishWordbookSummary] {
        filteredVisible.filter { !$0.effectiveIsPinned }
    }

    private let gridColumns = [
        GridItem(.flexible(), spacing: 14),
        GridItem(.flexible(), spacing: 14),
        GridItem(.flexible(), spacing: 14),
    ]

    var body: some View {
        ScrollView(.vertical, showsIndicators: true) {
            VStack(alignment: .leading, spacing: 18) {
                headerBar
                categoryFilterBar

                if !pinnedBooks.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 7) {
                            Image(systemName: "star.fill")
                                .font(.system(size: 13))
                                .foregroundStyle(Color(red: 0.78, green: 0.53, blue: 0.10))
                            Text("推荐置顶（最常学）")
                                .font(XiaoyaType.rounded(XiaoyaType.sectionTitle, weight: .bold))
                                .foregroundStyle(XiaoyaPalette.ink)
                            Text("\(pinnedBooks.count) 本")
                                .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 2)
                                .foregroundStyle(Color(red: 0.55, green: 0.35, blue: 0.03))
                                .background(Color(red: 0.99, green: 0.95, blue: 0.88), in: Capsule())
                        }
                        LazyVGrid(columns: gridColumns, spacing: 14) {
                            ForEach(Array(pinnedBooks.enumerated()), id: \.element.id) { idx, wb in
                                shelfBookCard(wb, index: idx, total: pinnedBooks.count, isPinnedGroup: true)
                            }
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 7) {
                        Text(pinnedBooks.isEmpty ? "已启用词书" : "其他已启用词书")
                            .font(XiaoyaType.rounded(XiaoyaType.sectionTitle, weight: .bold))
                            .foregroundStyle(XiaoyaPalette.ink)
                        Text("\(otherBooks.count) 本")
                            .font(XiaoyaType.rounded(XiaoyaType.caption))
                            .foregroundStyle(XiaoyaPalette.secondaryInk)
                    }
                    if otherBooks.isEmpty {
                        Text(selectedCategoryId == "all" ? "当前没有其他已启用词书。" : "该分类下暂无其他已启用词书。")
                            .font(XiaoyaType.rounded(XiaoyaType.subhead))
                            .foregroundStyle(XiaoyaPalette.secondaryInk)
                            .padding(.vertical, 12)
                    } else {
                        LazyVGrid(columns: gridColumns, spacing: 14) {
                            ForEach(Array(otherBooks.enumerated()), id: \.element.id) { idx, wb in
                                shelfBookCard(wb, index: idx, total: otherBooks.count, isPinnedGroup: false)
                            }
                        }
                    }
                }

                // Personal collections
                VStack(alignment: .leading, spacing: 10) {
                    Text("个人专属词本")
                        .font(XiaoyaType.rounded(XiaoyaType.sectionTitle, weight: .bold))
                        .foregroundStyle(XiaoyaPalette.ink)
                    HStack(spacing: 12) {
                        personalShelfCard(
                            key: "WRONG",
                            title: "错题本",
                            subtitle: "自动收录与手动添加的待复习词",
                            count: controller.mistakeWords.count,
                            tint: Color(red: 0.71, green: 0.24, blue: 0.22)
                        )
                        personalShelfCard(
                            key: "LOOKUP",
                            title: "随手查词本",
                            subtitle: "平时查过的生词记录",
                            count: controller.lookupWordCount,
                            tint: Color(red: 0.11, green: 0.42, blue: 0.71)
                        )
                        personalShelfCard(
                            key: "CUSTOM",
                            title: "自定义生词",
                            subtitle: "拍照识词与手工录入",
                            count: controller.customWordCount,
                            tint: XiaoyaAccentContrast(accent).onPaper
                        )
                    }
                }

                // Hidden books shelf (parent restore controls)
                if !controller.hiddenWordbooks.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Label(
                                "已隐藏词库（\(controller.hiddenWordbooks.count) 本，平时不打扰孩子）",
                                systemImage: "eye.slash"
                            )
                            .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .semibold))
                            .foregroundStyle(XiaoyaPalette.secondaryInk)
                            Spacer()
                            Button(showHiddenBooks || isOrganizingShelf ? "收起" : "展开查看 / 恢复") {
                                showHiddenBooks.toggle()
                            }
                            .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                        }
                        if showHiddenBooks || isOrganizingShelf {
                            LazyVGrid(columns: gridColumns, spacing: 10) {
                                ForEach(controller.hiddenWordbooks) { wb in
                                    HStack(spacing: 10) {
                                        EnglishWordbookMiniCover(book: wb, compact: true)
                                            .opacity(0.75)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(wb.title)
                                                .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                                                .foregroundStyle(XiaoyaPalette.ink)
                                                .lineLimit(1)
                                            Text("\(wb.effectiveCategoryName) · \(wb.wordCount) 词")
                                                .font(XiaoyaType.rounded(XiaoyaType.floor))
                                                .foregroundStyle(XiaoyaPalette.secondaryInk)
                                                .monospacedDigit()
                                        }
                                        Spacer(minLength: 4)
                                        Button("恢复显示") {
                                            Task { await controller.toggleWordbookHidden(wb) }
                                        }
                                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                                    }
                                    .padding(10)
                                    .background(XiaoyaPalette.cardSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            .strokeBorder(XiaoyaPalette.hairline, lineWidth: 1)
                                    )
                                }
                            }
                        }
                    }
                    .padding(14)
                    .background(XiaoyaPalette.subtleSurface.opacity(0.65), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(XiaoyaPalette.strongHairline, style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
                    )
                }
            }
            .padding(.trailing, 4)
            .padding(.bottom, 16)
        }
    }

    private var headerBar: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text("英语词库书架")
                        .font(XiaoyaType.rounded(20, weight: .bold))
                        .foregroundStyle(XiaoyaPalette.ink)
                    Text("当前展示 \(visibleBooks.count) 本")
                        .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 3)
                        .foregroundStyle(XiaoyaAccentContrast(accent).onPaper)
                        .background(accent.opacity(0.13), in: Capsule())
                }
                Text("点书名查看词表，点「加入侧栏」可在左侧直接打开这本书。")
                    .font(XiaoyaType.rounded(XiaoyaType.caption))
                    .foregroundStyle(XiaoyaPalette.secondaryInk)
            }
            Spacer()
            HStack(spacing: 8) {
                Button {
                    isOrganizingShelf.toggle()
                } label: {
                    Label(isOrganizingShelf ? "完成整理" : "整理书架", systemImage: isOrganizingShelf ? "checkmark" : "slider.horizontal.3")
                }
                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, emphasized: isOrganizingShelf, compact: true))

                Button(action: onManageCategories) {
                    Label("管理分类", systemImage: "folder")
                }
                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))

                Button(action: onCreateBook) {
                    Label("新建词书", systemImage: "plus")
                }
                .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent, compact: true))

                Button(action: onCloseShelf) {
                    Label("返回词表", systemImage: "chevron.left")
                }
                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
            }
        }
    }

    private var categoryFilterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 7) {
                categoryChip(id: "all", label: "全部分类", count: visibleBooks.count)
                ForEach(controller.wordbookCategories) { cat in
                    let count = visibleBooks.filter { $0.categoryId == cat.id }.count
                    categoryChip(id: cat.id, label: cat.name, count: count)
                }
            }
            .padding(.vertical, 2)
        }
    }

    private func categoryChip(id: String, label: String, count: Int) -> some View {
        let active = selectedCategoryId == id
        return Button {
            selectedCategoryId = id
        } label: {
            HStack(spacing: 5) {
                Text(label)
                    .font(XiaoyaType.rounded(XiaoyaType.caption, weight: active ? .semibold : .medium))
                Text("\(count)")
                    .font(XiaoyaType.rounded(XiaoyaType.floor, weight: .medium))
                    .monospacedDigit()
                    .opacity(0.8)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .foregroundStyle(active ? XiaoyaAccentContrast(accent).onPaper : XiaoyaPalette.secondaryInk)
            .background(active ? accent.opacity(0.14) : XiaoyaPalette.cardSurface, in: Capsule())
            .overlay(
                Capsule().strokeBorder(active ? accent.opacity(0.45) : XiaoyaPalette.hairline, lineWidth: 1)
            )
        }
        .buttonStyle(WordbankHoverButtonStyle())
    }

    private func shelfBookCard(_ wb: EnglishWordbookSummary, index: Int, total: Int, isPinnedGroup: Bool) -> some View {
        let isSelected = controller.selectedCatalogKey == "BOOK:\(wb.id)"
        let coverColor = EnglishWordbookCoverPalette.color(for: wb)
        let pct = Int((wb.masteryRatio * 100).rounded())
        return VStack(alignment: .leading, spacing: 11) {
            HStack(alignment: .top, spacing: 12) {
                Button {
                    controller.selectCatalog("BOOK:\(wb.id)")
                    onCloseShelf()
                } label: {
                    EnglishWordbookMiniCover(book: wb, compact: false)
                }
                .buttonStyle(.plain)

                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 6) {
                        Text(wb.effectiveIsPinned ? "置顶 #\(index + 1)" : wb.effectiveCategoryName)
                            .font(XiaoyaType.rounded(XiaoyaType.floor, weight: .semibold))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .foregroundStyle(wb.effectiveIsPinned ? Color(red: 0.55, green: 0.35, blue: 0.03) : XiaoyaPalette.secondaryInk)
                            .background(wb.effectiveIsPinned ? Color(red: 0.99, green: 0.95, blue: 0.88) : XiaoyaPalette.subtleSurface, in: Capsule())
                        Spacer(minLength: 4)
                        Text("\(wb.wordCount) 词")
                            .font(XiaoyaType.rounded(XiaoyaType.floor, weight: .medium))
                            .monospacedDigit()
                            .foregroundStyle(XiaoyaPalette.secondaryInk)
                    }

                    Button {
                        controller.selectCatalog("BOOK:\(wb.id)")
                        onCloseShelf()
                    } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(wb.title)
                                .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .bold))
                                .foregroundStyle(XiaoyaPalette.ink)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                        }
                    }
                    .buttonStyle(.plain)

                    let key = EnglishSidebarShortcut.book(wb).id
                    let selected = controller.sidebarKeys.contains(key)
                    Button {
                        Task {
                            await controller.saveSidebarShortcuts(
                                adding: selected ? [] : [key], removing: selected ? [key] : []
                            )
                        }
                    } label: {
                        Label(selected ? "已加侧栏" : "加入侧栏", systemImage: selected ? "checkmark.circle.fill" : "sidebar.left")
                            .font(XiaoyaType.rounded(XiaoyaType.floor, weight: .semibold))
                            .foregroundStyle(selected ? XiaoyaAccentContrast(accent).onPaper : XiaoyaPalette.secondaryInk)
                            .padding(.vertical, 3)
                    }
                    .buttonStyle(.plain)
                    .disabled(controller.isSavingShortcuts)
                    .help(selected ? "从侧边栏移除「\(wb.title)」" : "把「\(wb.title)」加入侧边栏")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text("已掌握 \(wb.effectiveMasteredCount) 词")
                        .font(XiaoyaType.rounded(XiaoyaType.floor))
                        .monospacedDigit()
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                    Spacer()
                    Text("\(pct)%")
                        .font(XiaoyaType.rounded(XiaoyaType.floor, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(XiaoyaAccentContrast(accent).onPaper)
                }
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(XiaoyaPalette.subtleSurface)
                        Capsule()
                            .fill(coverColor)
                            .frame(width: max(0, geo.size.width * wb.masteryRatio))
                    }
                }
                .frame(height: 5)
            }

            if isOrganizingShelf {
                HStack(spacing: 6) {
                    Button {
                        Task { await controller.toggleWordbookPinned(wb) }
                    } label: {
                        Image(systemName: wb.effectiveIsPinned ? "star.fill" : "star")
                            .foregroundStyle(wb.effectiveIsPinned ? Color(red: 0.78, green: 0.53, blue: 0.10) : XiaoyaPalette.secondaryInk)
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                    .help(wb.effectiveIsPinned ? "取消推荐置顶" : "设为推荐置顶")

                    Button {
                        Task { await controller.moveWordbookOrder(wb, delta: -1, pinnedGroup: isPinnedGroup) }
                    } label: {
                        Image(systemName: "chevron.left")
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                    .disabled(index == 0)
                    .help("向前排")

                    Button {
                        Task { await controller.moveWordbookOrder(wb, delta: 1, pinnedGroup: isPinnedGroup) }
                    } label: {
                        Image(systemName: "chevron.right")
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                    .disabled(index >= total - 1)
                    .help("向后排")

                    Button {
                        Task { await controller.toggleWordbookHidden(wb) }
                    } label: {
                        Image(systemName: "eye.slash")
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                    .help("在客户端隐藏此词库")

                    Spacer(minLength: 2)

                    Button("编辑") {
                        onEditBook(wb)
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                }
                .padding(.top, 4)
            } else {
                HStack(spacing: 8) {
                    if wb.isCustomBook {
                        Button {
                            onAddWordsToBook(wb)
                        } label: {
                            Label("添加词汇", systemImage: "plus")
                        }
                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                    }
                    Spacer()
                    Button {
                        controller.selectCatalog("BOOK:\(wb.id)")
                        onCloseShelf()
                    } label: {
                        Text(isSelected ? "继续浏览 →" : "进入看词 →")
                    }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, emphasized: isSelected, compact: true))
                }
            }
        }
        .padding(14)
        .background(XiaoyaPalette.cardSurface, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .strokeBorder(isSelected ? accent.opacity(0.6) : XiaoyaPalette.hairline, lineWidth: isSelected ? 1.5 : 1)
        )
    }

    private func personalShelfCard(key: String, title: String, subtitle: String, count: Int, tint: Color) -> some View {
        Button {
            controller.selectCatalog(key)
            onCloseShelf()
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .bold))
                        .foregroundStyle(XiaoyaPalette.ink)
                    Text(subtitle)
                        .font(XiaoyaType.rounded(XiaoyaType.floor))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                }
                Spacer()
                Text("\(count) 词")
                    .font(XiaoyaType.rounded(XiaoyaType.subhead, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(tint)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(XiaoyaPalette.cardSurface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(XiaoyaPalette.hairline, lineWidth: 1)
            )
        }
        .buttonStyle(WordbankHoverButtonStyle())
    }
}

// MARK: - Create / Edit Wordbook Sheet (Client Parent Maintenance)

struct EnglishWordbookEditorSheet: View {
    @ObservedObject var controller: EnglishStudyController
    let accent: Color
    let editingBook: EnglishWordbookSummary?
    let onCreatedAndAddWords: ((EnglishWordbookSummary) -> Void)?

    @Environment(\.dismiss) private var dismiss
    @State private var title: String = ""
    @State private var description: String = ""
    @State private var categoryId: String = "custom"
    @State private var coverColorHex: String = "#2E8275"
    @State private var isPinned: Bool = true
    @State private var isHidden: Bool = false
    @State private var addWordsImmediately: Bool = true
    @State private var isSaving: Bool = false
    @State private var isConfirmingDelete: Bool = false

    private var isCreate: Bool { editingBook == nil }
    private var isCustom: Bool { editingBook == nil || (editingBook?.isCustomBook == true) }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(isCreate ? "新建自定义词书" : "编辑词书 · \(editingBook?.title ?? "")")
                        .font(XiaoyaType.rounded(XiaoyaType.sectionTitle, weight: .bold))
                        .foregroundStyle(XiaoyaPalette.ink)
                    Text(isCreate ? "建好后可立即手工输入或拍照添加生词，并实时同步家长后台" : "调整词书分类、封面配色、推荐置顶或客户端可见状态")
                        .font(XiaoyaType.rounded(XiaoyaType.caption))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                }
                Spacer()
                Button("取消") { dismiss() }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
            }

            if isCustom {
                VStack(alignment: .leading, spacing: 5) {
                    Text("词书名称")
                        .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                    TextField("例如：牛津树阅读生词 / 校外班补充词", text: $title)
                        .textFieldStyle(.roundedBorder)
                }
                VStack(alignment: .leading, spacing: 5) {
                    Text("简介说明（选填）")
                        .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                    TextField("例如：五年级绘本与阅读积累词汇", text: $description)
                        .textFieldStyle(.roundedBorder)
                }
            }

            VStack(alignment: .leading, spacing: 5) {
                Text("所属词库分类")
                    .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                    .foregroundStyle(XiaoyaPalette.secondaryInk)
                Picker("", selection: $categoryId) {
                    ForEach(controller.wordbookCategories) { cat in
                        Text(cat.name).tag(cat.id)
                    }
                }
                .labelsHidden()
                .frame(width: 240)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("书本封面配色")
                    .font(XiaoyaType.rounded(XiaoyaType.caption, weight: .semibold))
                    .foregroundStyle(XiaoyaPalette.secondaryInk)
                HStack(spacing: 8) {
                    ForEach(EnglishWordbookCoverPalette.swatches) { sw in
                        let active = coverColorHex.uppercased() == sw.hex.uppercased()
                        Button {
                            coverColorHex = sw.hex
                        } label: {
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(sw.color)
                                .frame(width: 26, height: 26)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                                        .strokeBorder(active ? XiaoyaPalette.ink : Color.black.opacity(0.14), lineWidth: active ? 2.5 : 1)
                                )
                        }
                        .buttonStyle(.plain)
                        .help(sw.label)
                    }
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                Toggle("推荐置顶（排在客户端常用书架最前面）", isOn: $isPinned)
                    .toggleStyle(.checkbox)
                    .font(XiaoyaType.rounded(XiaoyaType.subhead))
                    .onChange(of: isPinned) { _, newVal in
                        if newVal { isHidden = false }
                    }
                if isCreate {
                    Toggle("创建完成后立即添加生词", isOn: $addWordsImmediately)
                        .toggleStyle(.checkbox)
                        .font(XiaoyaType.rounded(XiaoyaType.subhead))
                } else {
                    Toggle("在客户端隐藏此词库（不常用时可隐藏，随时可恢复）", isOn: $isHidden)
                        .toggleStyle(.checkbox)
                        .font(XiaoyaType.rounded(XiaoyaType.subhead))
                        .onChange(of: isHidden) { _, newVal in
                            if newVal { isPinned = false }
                        }
                }
            }

            HStack {
                if let wb = editingBook, wb.isCustomBook {
                    if isConfirmingDelete {
                        Button("确认删除词书") {
                            Task {
                                isSaving = true
                                let ok = await controller.deleteCustomWordbook(wb)
                                isSaving = false
                                if ok { dismiss() }
                            }
                        }
                        .buttonStyle(XiaoyaSecondaryButtonStyle(accent: XiaoyaPalette.statusCoral, emphasized: true, compact: true))
                        .disabled(isSaving)
                        Button("取消删除") { isConfirmingDelete = false }
                            .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                    } else {
                        Button("删除此自定义词书") { isConfirmingDelete = true }
                            .buttonStyle(XiaoyaSecondaryButtonStyle(accent: XiaoyaPalette.statusCoral, compact: true))
                    }
                }

                Spacer()

                Button(isSaving ? "保存中…" : (isCreate ? "创建词书" : "保存设置")) {
                    Task { await save() }
                }
                .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent))
                .disabled(isSaving || (isCustom && title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty))
            }
        }
        .padding(22)
        .frame(width: 520)
        .background(XiaoyaPalette.stagePaper)
        .onAppear {
            if let wb = editingBook {
                title = wb.title
                description = wb.description
                categoryId = wb.categoryId ?? controller.wordbookCategories.first?.id ?? "custom"
                coverColorHex = wb.coverColor ?? "#2E8275"
                isPinned = wb.effectiveIsPinned
                isHidden = wb.effectiveIsHidden
            } else {
                categoryId = controller.wordbookCategories.first(where: { $0.id == "custom" })?.id
                    ?? controller.wordbookCategories.first?.id
                    ?? "custom"
                coverColorHex = "#2E8275"
                isPinned = true
                isHidden = false
            }
        }
    }

    private func save() async {
        isSaving = true
        defer { isSaving = false }
        if let wb = editingBook {
            let ok = await controller.updateWordbookMeta(
                wb,
                title: isCustom ? title.trimmingCharacters(in: .whitespacesAndNewlines) : nil,
                description: isCustom ? description.trimmingCharacters(in: .whitespacesAndNewlines) : nil,
                categoryId: categoryId,
                isPinned: isHidden ? false : isPinned,
                isHidden: isHidden,
                coverColor: coverColorHex
            )
            if ok {
                controller.showBanner("已保存「\(isCustom ? title : wb.title)」设置")
                dismiss()
            }
        } else {
            if let created = await controller.createWordbook(
                title: title,
                description: description,
                categoryId: categoryId,
                isPinned: isPinned,
                coverColor: coverColorHex
            ) {
                let openAdd = addWordsImmediately
                dismiss()
                if openAdd {
                    onCreatedAndAddWords?(created)
                }
            }
        }
    }
}

// MARK: - Manage Wordbook Categories Sheet

struct EnglishWordbookCategoryManagerSheet: View {
    @ObservedObject var controller: EnglishStudyController
    let accent: Color

    @Environment(\.dismiss) private var dismiss
    @State private var draftItems: [DraftCat] = []
    @State private var isSaving: Bool = false

    struct DraftCat: Identifiable {
        let localId = UUID()
        var id: String
        var name: String
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("管理词库分类")
                        .font(XiaoyaType.rounded(XiaoyaType.sectionTitle, weight: .bold))
                        .foregroundStyle(XiaoyaPalette.ink)
                    Text("可新增、改名、排序或删除分类，保存后与家长后台实时同步")
                        .font(XiaoyaType.rounded(XiaoyaType.caption))
                        .foregroundStyle(XiaoyaPalette.secondaryInk)
                }
                Spacer()
                Button("取消") { dismiss() }
                    .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
            }

            ScrollView(.vertical, showsIndicators: true) {
                VStack(spacing: 8) {
                    ForEach(draftItems.indices, id: \.self) { idx in
                        HStack(spacing: 8) {
                            TextField("分类名称", text: $draftItems[idx].name)
                                .textFieldStyle(.roundedBorder)

                            Button {
                                guard idx > 0 else { return }
                                draftItems.swapAt(idx, idx - 1)
                            } label: {
                                Image(systemName: "arrow.up")
                            }
                            .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                            .disabled(idx == 0)

                            Button {
                                guard idx + 1 < draftItems.count else { return }
                                draftItems.swapAt(idx, idx + 1)
                            } label: {
                                Image(systemName: "arrow.down")
                            }
                            .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))
                            .disabled(idx + 1 >= draftItems.count)

                            Button("删除") {
                                guard draftItems.count > 1 else { return }
                                draftItems.remove(at: idx)
                            }
                            .buttonStyle(XiaoyaSecondaryButtonStyle(accent: XiaoyaPalette.statusCoral, compact: true))
                            .disabled(draftItems.count <= 1)
                        }
                    }
                }
            }
            .frame(maxHeight: 260)

            HStack {
                Button {
                    draftItems.append(DraftCat(id: "", name: ""))
                } label: {
                    Label("新增分类", systemImage: "plus")
                }
                .buttonStyle(XiaoyaSecondaryButtonStyle(accent: accent, compact: true))

                Spacer()

                Button(isSaving ? "保存中…" : "保存分类") {
                    Task {
                        isSaving = true
                        let ok = await controller.saveWordbookCategories(
                            draftItems.map { (id: $0.id, name: $0.name) }
                        )
                        isSaving = false
                        if ok { dismiss() }
                    }
                }
                .buttonStyle(XiaoyaPrimaryButtonStyle(accent: accent))
                .disabled(isSaving)
            }
        }
        .padding(22)
        .frame(width: 480)
        .background(XiaoyaPalette.stagePaper)
        .onAppear {
            draftItems = controller.wordbookCategories.map { DraftCat(id: $0.id, name: $0.name) }
            if draftItems.isEmpty {
                draftItems = [DraftCat(id: "custom", name: "家庭自建")]
            }
        }
    }
}
