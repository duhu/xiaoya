import Foundation
import Observation
import SwiftUI

/// Lives in the studio so the tutor can dismiss the sheet without losing the worksheet.
@Observable
final class ExamBankSession {
    enum Mode: String, CaseIterable { case read = "看题", compose = "组卷" }
    var mode: Mode = .read
    var accent = ExamBankAppearance.color(from: ProcessInfo.processInfo.environment["XIAOYA_BANK_ACCENT"])
    var filter = ExamBankFilter()
    var selectedID: String?
    private(set) var checked = Set<String>()
    private(set) var selectionOrder: [String] = []
    var closeRequest = 0
    @ObservationIgnored private var exitAfterDismissal = false
    @ObservationIgnored private var localByDisplayID: [String: String] = [:]
    var displayLimit = batchSize
    var sidebarHidden = false
    var expandedUnits = Set<String>()
    var collapsedBooks = Set<String>()
    static let batchSize = 60

    /// A blocked request must not become a delayed quit when the child finishes editing.
    func prepareForExit(hasChildSheet: Bool, busy: Bool) -> Bool {
        guard !hasChildSheet, !busy else { return false }
        exitAfterDismissal = true
        return true
    }

    func consumeExitRequest() -> Bool {
        defer { exitAfterDismissal = false }
        return exitAfterDismissal
    }

    /// Matching a scan to a workbook changes its display ID. Keep the previous aliases
    /// across sheet dismissal, and remap the draft before pruning missing rows.
    func reconcileBank(_ bank: [ExamBankQuestion], complete: Bool) {
        var nextLocal: [String: String] = [:]
        var displayByLocal: [String: String] = [:]
        let visible = Set(bank.map(\.id))
        for q in bank {
            if let local = q.localQuestionId {
                nextLocal[q.id] = local
                displayByLocal[local] = q.id
            }
        }
        func resolve(_ id: String) -> String? {
            if visible.contains(id) { return id }
            if let mapped = displayByLocal[localByDisplayID[id] ?? id] { return mapped }
            return complete ? nil : id
        }
        var remapped = Set<String>()
        selectionOrder = selectionOrder.compactMap { id in
            guard let next = resolve(id), remapped.insert(next).inserted else { return nil }
            return next
        }
        checked = remapped
        selectedID = selectedID.flatMap(resolve)
        if !complete {
            for id in checked where nextLocal[id] == nil {
                nextLocal[id] = localByDisplayID[id]
            }
        }
        localByDisplayID = nextLocal
    }

    func reconcile(_ results: [ExamBankQuestion], resetLimit: Bool = false) {
        if resetLimit { displayLimit = Self.batchSize }
        if let index = results.firstIndex(where: { $0.id == selectedID }) {
            displayLimit = max(displayLimit, (index / Self.batchSize + 1) * Self.batchSize)
        } else {
            selectedID = results.first?.id
        }
    }

    func move(_ delta: Int, in results: [ExamBankQuestion]) {
        guard let index = results.firstIndex(where: { $0.id == selectedID }),
              results.indices.contains(index + delta) else { return }
        selectedID = results[index + delta].id
        reconcile(results)
    }

    func toggle(_ id: String) {
        if checked.insert(id).inserted {
            selectionOrder.append(id)
        } else {
            remove(id)
        }
    }

    func remove(_ id: String) {
        guard checked.remove(id) != nil else { return }
        selectionOrder.removeAll { $0 == id }
    }

    func clearSelection() {
        checked.removeAll()
        selectionOrder.removeAll()
    }

    func select(_ results: [ExamBankQuestion], loadedOnly: Bool) {
        for q in results.prefix(loadedOnly ? displayLimit : results.count) where checked.insert(q.id).inserted {
            selectionOrder.append(q.id)
        }
    }

    func deselect(_ results: [ExamBankQuestion]) {
        checked.subtract(results.map(\.id))
        selectionOrder.removeAll { !checked.contains($0) }
    }

    /// A filter, a refresh or the same source sheet appearing again must not reorder the draft.
    func worksheet(in bank: [ExamBankQuestion]) -> [ExamBankQuestion] {
        guard !checked.isEmpty else { return [] }
        var selected: [String: ExamBankQuestion] = [:]
        for q in bank where checked.contains(q.id) { selected[q.id] = q }
        return selectionOrder.compactMap { selected[$0] }
    }
}

/// A cancelled refresh can finish after its successor has started.
@Observable
final class ExamBankRefresh {
    private var active: UUID?
    var isLoading: Bool { active != nil }

    func begin() -> UUID {
        let request = UUID()
        active = request
        return request
    }

    func accepts(_ request: UUID) -> Bool {
        active == request && !Task.isCancelled
    }

    func finish(_ request: UUID) {
        if active == request { active = nil }
    }
}

struct ExamBankLayout {
    let width: CGFloat
    let hidden: Bool

    var compact: Bool { width < 1176 }
    var sidebar: CGFloat { compact || hidden ? 0 : min(240, max(210, width * 0.18)) }
    var maxList: CGFloat { min(410, max(320, min(width * 0.265, width - sidebar - 644))) }
    var idealList: CGFloat { min(maxList, max(320, width * 0.25)) }
}

enum ExamBankText {
    // A math operator, a blank or a counting object is part of the question.
    // Use plain text equivalents for pictographs that default to a color font.
    private static let equivalents: [UInt32: String] = [
        0x2B1B: "■", 0x2B1C: "□", 0x26AB: "●", 0x26AA: "○",
        0x2705: "✓", 0x274C: "×", 0x274E: "×", 0x2795: "+", 0x2796: "−", 0x2797: "÷",
        0x1F53A: "▲", 0x1F53B: "▼", 0x2B50: "☆", 0x1F31F: "★",
        0x1F34E: "〔苹果〕", 0x1F34F: "〔青苹果〕", 0x1F350: "〔梨〕",
        0x1F34C: "〔香蕉〕", 0x1F34A: "〔橘子〕", 0x1F347: "〔葡萄〕", 0x1F349: "〔西瓜〕",
        0x1F534: "〔红圆〕", 0x1F535: "〔蓝圆〕", 0x1F7E2: "〔绿圆〕", 0x1F7E1: "〔黄圆〕",
        0x1F7E5: "〔红方块〕", 0x1F7E6: "〔蓝方块〕", 0x1F7E9: "〔绿方块〕", 0x1F7E8: "〔黄方块〕"
    ]

    static func content(_ text: String) -> String {
        var result = ""
        for character in text {
            guard let scalar = character.unicodeScalars.first else { continue }
            if let replacement = equivalents[scalar.value] {
                result += replacement
            } else if scalar.properties.isEmojiPresentation {
                // Keep unfamiliar counting objects distinguishable without a color glyph.
                if scalar.value != 0x1F389, let name = scalar.properties.name {
                    result += "〔\(name.lowercased())〕"
                }
            } else if scalar.properties.isEmoji {
                result.unicodeScalars.append(scalar)
                if scalar.value > 0xFF { result.unicodeScalars.append("\u{FE0E}") }
            } else {
                result.append(character)
            }
        }
        return result
    }
}

enum ExamBankAppearance {
    static let accentChanged = Notification.Name("cn.pang.xiaoya.bank.accent.\(ProcessInfo.processInfo.processIdentifier)")

    static func color(from hex: String?) -> Color {
        // Default forest green is used only by stand-alone launches or an invalid theme event.
        let rgb: UInt32
        if let hex, hex.count == 7, hex.first == "#",
           hex.dropFirst().allSatisfy(\.isHexDigit), let value = UInt32(hex.dropFirst(), radix: 16) {
            rgb = value
        } else {
            rgb = 0x1F7A5C
        }
        return Color(.sRGB, red: Double(rgb >> 16) / 255, green: Double((rgb >> 8) & 255) / 255,
                     blue: Double(rgb & 255) / 255)
    }
}

extension View {
    /// Confine the desktop's warm paper appearance to the bank presentation, including child panels.
    func examBankPaper(accent: Color) -> some View {
        // Menus, checkmarks and focus rings draw directly on paper. Filled buttons keep the desktop RGB.
        let tint = XiaoyaAccentContrast(accent).onPaper
        return self
            .font(XiaoyaType.system(XiaoyaType.body))
            .foregroundStyle(XiaoyaPalette.ink)
            .tint(tint)
            .accentColor(tint)
            .background(XiaoyaPalette.stagePaper)
            .environment(\.colorScheme, .light)
            .preferredColorScheme(.light)
    }
}
