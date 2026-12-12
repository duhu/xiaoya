import CoreGraphics
import Foundation
import ImageIO
import PDFKit
import SwiftUI
import Testing
@testable import ExamCropKit

private func bankSample(_ number: Int, sheet: String = "math") throws -> ExamBankQuestion {
    let data = try JSONSerialization.data(withJSONObject: [
        "id": "q\(number)", "sheetId": sheet, "stem": "图形问题 \(number)",
        "displayNumber": "\(number)", "subject": "数学"
    ])
    return try ExamPlatformQuestionBankClient.decodeSingleQuestion(from: data)
}

@Test
func bankSessionKeepsReadingPositionAndWorksheetIndependent() throws {
    let session = ExamBankSession()
    let bank = try (0..<3).map { try bankSample($0) }
    session.reconcile(bank)
    session.mode = .compose
    session.toggle("q2")
    #expect(session.selectedID == "q0")
    session.move(1, in: bank)
    session.mode = .read
    #expect(session.selectedID == "q1")
    #expect(session.checked == ["q2"])
    session.reconcile([bank[0]], resetLimit: true)
    #expect(session.selectedID == "q0")
    session.reconcile([])
    #expect(session.selectedID == nil)
    #expect(session.worksheet(in: bank).map(\.id) == ["q2"])
}

@Test
func bankSelectAllDistinguishesLoadedResultsAndPreservesOtherChapters() throws {
    let session = ExamBankSession()
    let bank = try (0..<791).map { try bankSample($0) }
    session.toggle("unrelated")
    session.select(bank, loadedOnly: true)
    #expect(session.checked.count == 61)
    #expect(session.checked.contains("q59"))
    #expect(!session.checked.contains("q60"))
    session.select(bank, loadedOnly: false)
    #expect(session.worksheet(in: bank).count == 791)
    session.deselect(bank)
    #expect(session.checked == ["unrelated"])
}

@Test
func bankKeyboardNavigationLoadsNextBatchAndRestoresDistantSelection() throws {
    let session = ExamBankSession()
    let bank = try (0..<125).map { try bankSample($0) }
    session.selectedID = "q59"
    session.move(1, in: bank)
    #expect(session.selectedID == "q60")
    #expect(session.displayLimit == 120)
    session.selectedID = "q124"
    session.reconcile(bank, resetLimit: true)
    #expect(session.displayLimit >= 125)
    session.move(1, in: bank)
    #expect(session.selectedID == "q124")
    session.reconcile([bank[0]], resetLimit: true)
    #expect(session.displayLimit == 60)
    session.move(-1, in: [bank[0]])
    #expect(session.selectedID == "q0")
}

@Test
func worksheetSummaryUsesActualCrossSheetExportOrder() async throws {
    let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let store = ExamQuestionBankStore(baseDirectory: dir)
    defer { try? FileManager.default.removeItem(at: dir) }
    var bank = try [bankSample(1), bankSample(2, sheet: "other"), bankSample(3)]
    for i in bank.indices {
        bank[i].stem = ["Alpha", "Bravo", "Charlie"][i]
        bank[i].structured = nil
    }
    let session = ExamBankSession()
    for order in [[1, 2, 0], [2, 1, 0]] {
        session.clearSelection()
        for index in order { session.toggle(bank[index].id) }
        let selected = session.worksheet(in: bank)
        let sheets = try await store.buildExportInputs(for: selected)
        let expected = order.map { bank[$0].stem }
        #expect(selected.map(\.stem) == expected)
        #expect(sheets.flatMap { $0.document.questions.map(\.stem) } == expected)
        let pdf = try ExamWorksheetRenderer.renderPDFData(sheets: sheets)
        let text = try #require(PDFDocument(data: pdf)?.string)
        let folder = try ExamDocumentExporter.exportCombinedMarkdownBundle(sheets: sheets, to: dir, basename: "跨卷")
        let markdown = try String(contentsOf: folder.appending(path: "跨卷-净题整理.md"), encoding: .utf8)
        for output in [text, markdown] {
            let positions = try expected.map { word in try #require(output.range(of: word)?.lowerBound) }
            #expect(positions == positions.sorted())
        }
    }
}

@Test
func bankBulkSelectionKeepsPriorOrderAndReselectionAppends() throws {
    let bank = try (0..<65).map { try bankSample($0) }
    let session = ExamBankSession()
    session.toggle("q64")
    session.toggle("q3")
    session.select(bank, loadedOnly: true)
    #expect(Array(session.selectionOrder.prefix(5)) == ["q64", "q3", "q0", "q1", "q2"])
    #expect(session.selectionOrder.count == 61)
    session.deselect(Array(bank.prefix(60)))
    #expect(session.selectionOrder == ["q64"])
    session.select([bank[5], bank[1], bank[5]], loadedOnly: false)
    session.toggle("q5")
    session.toggle("q5")
    session.reconcileBank(Array(bank.reversed()), complete: true)
    #expect(session.worksheet(in: bank).map(\.id) == ["q64", "q1", "q5"])
    #expect(session.checked == Set(session.selectionOrder))
    session.clearSelection()
    #expect(session.checked.isEmpty && session.selectionOrder.isEmpty)
}

@Test
func bankRepeatedSheetKeepsSharedPassagesDistinctAcrossSources() async throws {
    let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let store = ExamQuestionBankStore(baseDirectory: dir)
    var bank = try [bankSample(1), bankSample(2, sheet: "other"), bankSample(3)]
    for i in bank.indices {
        bank[i].passageId = "p1"
        bank[i].passageContent = i == 1 ? "乙卷材料" : "甲卷材料"
    }
    let sheets = try await store.buildExportInputs(for: bank)
    #expect(sheets.map(\.bankSourceIndex) == [0, 1, 0])
    let folder = try ExamDocumentExporter.exportCombinedMarkdownBundle(sheets: sheets, to: dir, basename: "阅读")
    let markdown = try String(contentsOf: folder.appending(path: "阅读-净题整理.md"), encoding: .utf8)
    #expect(markdown.components(separatedBy: "甲卷材料").count == 2)
    #expect(markdown.components(separatedBy: "乙卷材料").count == 2)
}

@Test
func bankLayoutKeepsReadingWidthAndManualSidebarPreference() {
    let compact = ExamBankLayout(width: 1020 - 24, hidden: false)
    #expect(compact.compact)
    #expect(compact.sidebar == 0)
    let wide = ExamBankLayout(width: 1440 - 24, hidden: false)
    #expect(wide.sidebar == 240)
    #expect(ExamBankLayout(width: 1440 - 24, hidden: true).sidebar == 0)
    for width in stride(from: 1020, through: 1920, by: 1) {
        let layout = ExamBankLayout(width: CGFloat(width - 24), hidden: false)
        #expect(layout.width - layout.sidebar - layout.maxList - 2 >= 640)
    }
}

@Test
func bankReadingPreservesMathSpacingAndStripsPresentationEmoji() {
    let arithmetic = "  103\n×   8\n─────\n  824"
    #expect(ExamBankText.content(arithmetic) == arithmetic)
    #expect(ExamBankText.content("请填空（    ）\u{1F389}") == "请填空（    ）")
}

@Test
func bankLearningContentKeepsDirectionsMarksBlanksAndIndentation() {
    let symbols = "　甲地 ↔ 乙地\n\t在正确的答案后画✔，错误的画✖。"
    let plain = ExamBankText.content(symbols).replacingOccurrences(of: "\u{FE0E}", with: "")
    #expect(plain == symbols)
    #expect(ExamBankText.content("6 \u{2795} \u{2B1C} = 12") == "6 + □ = 12")
    #expect(ExamBankText.content("\u{1F34E}\u{1F34E}") == "〔苹果〕〔苹果〕")
    let suns = ExamBankText.content("☀\u{FE0F}☀☀")
    #expect(suns.count == 3)
    #expect(!suns.unicodeScalars.contains("\u{FE0F}"))
}

@Test
func bankReconcilesCheckedAndCurrentScanAcrossOfflineAndOnlineIDs() throws {
    let session = ExamBankSession()
    var scan = try bankSample(11)
    var canonical = try bankSample(22)
    scan.canonicalHash = String(repeating: "a", count: 64)
    canonical.canonicalHash = scan.canonicalHash
    let local = ExamUnifiedQuestionBankMerger.merge(local: [scan], remote: [])
    let online = ExamUnifiedQuestionBankMerger.merge(local: [scan], remote: [canonical])
    #expect(online.first?.localQuestionId == scan.id)
    session.reconcileBank(local, complete: false)
    session.reconcile(local)
    session.toggle(scan.id)
    session.reconcileBank(online, complete: true)
    #expect(session.selectedID == canonical.id)
    #expect(session.checked == [canonical.id])
    session.reconcileBank(local, complete: false)
    #expect(session.selectedID == scan.id)
    #expect(session.worksheet(in: local).map(\.id) == [scan.id])
    session.reconcileBank(online, complete: true)
    #expect(session.checked == [canonical.id])
}

@Test
func bankKeepsOfflineOnlySelectionsUntilACompleteResponse() throws {
    let session = ExamBankSession()
    let bank = try [bankSample(1), bankSample(2)]
    session.select(bank, loadedOnly: false)
    session.reconcileBank([bank[0]], complete: false)
    #expect(session.checked.count == 2)
    #expect(session.worksheet(in: [bank[0]]).count == 1)
    session.reconcileBank(bank, complete: true)
    #expect(session.worksheet(in: bank).count == 2)
    session.reconcileBank([bank[0]], complete: true)
    #expect(session.checked == [bank[0].id])
}

@Test
func bankLatestRefreshOwnsResultsAndLoadingState() {
    let loader = ExamBankRefresh()
    let old = loader.begin()
    let latest = loader.begin()
    #expect(!loader.accepts(old))
    loader.finish(old)
    #expect(loader.isLoading)
    #expect(loader.accepts(latest))
    loader.finish(latest)
    #expect(!loader.isLoading)
    #expect(!loader.accepts(old))
}

@Test
func bankCancelledRefreshCannotPublishOfflineState() async {
    let accepted = await Task {
        let loader = ExamBankRefresh()
        let token = loader.begin()
        withUnsafeCurrentTask { $0?.cancel() }
        return loader.accepts(token)
    }.value
    #expect(!accepted)
}

@Test
func bankExitWaitsForDismissalAndNeverDefersABlockedQuit() {
    let session = ExamBankSession()
    #expect(!session.prepareForExit(hasChildSheet: true, busy: false))
    #expect(!session.consumeExitRequest())
    #expect(!session.prepareForExit(hasChildSheet: false, busy: true))
    #expect(!session.consumeExitRequest())
    #expect(session.prepareForExit(hasChildSheet: false, busy: false))
    #expect(session.consumeExitRequest())
    #expect(!session.consumeExitRequest())
}

@Test
func bankExportRejectsMissingCorruptAndUncroppableFigures() async throws {
    let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let store = ExamQuestionBankStore(baseDirectory: dir)
    try Data("invalid".utf8).write(to: dir.appending(path: "corrupt.png"))
    for path in ["missing.png", "corrupt.png", nil] {
        var item = try bankSample(42)
        item.figures = [ExamBankFigureAsset(box: .init(x1: 0, y1: 0, x2: 1, y2: 1), cleanAssetPath: path)]
        do {
            _ = try await store.buildExportInputs(for: [item])
            Issue.record("A required figure was silently dropped")
        } catch let error as ExamDocumentExporter.MissingFigure {
            #expect(error.number == "42")
            #expect(error.localizedDescription.contains("第 42 题"))
        }
    }
}

@Test
func bankPreviewAndMarkdownShareValidatedCleanAndCroppedImages() async throws {
    let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let store = ExamQuestionBankStore(baseDirectory: dir)
    let path = dir.appending(path: "diagram.png")
    let ctx = try #require(CGContext(data: nil, width: 128, height: 96, bitsPerComponent: 8, bytesPerRow: 0,
                                     space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    ctx.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
    ctx.fill(CGRect(x: 0, y: 0, width: 128, height: 96))
    ctx.stroke(CGRect(x: 10, y: 12, width: 84, height: 45), width: 3)
    let image = try #require(ctx.makeImage())
    let dest = try #require(CGImageDestinationCreateWithURL(path as CFURL, "public.png" as CFString, 1, nil))
    CGImageDestinationAddImage(dest, image, nil)
    try #require(CGImageDestinationFinalize(dest))
    let cachedPath = "assets/aa/\(String(repeating: "a", count: 64)).png"
    let cachedURL = store.assetURL(for: cachedPath)
    try FileManager.default.createDirectory(at: cachedURL.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data("partial".utf8).write(to: cachedURL)
    let bytes = try Data(contentsOf: path)
    #expect(try store.saveCachedRemoteAsset(bytes, relativePath: cachedPath) != nil)
    #expect(try Data(contentsOf: cachedURL) == bytes)
    #expect(try store.saveCachedRemoteAsset(Data("bad".utf8), relativePath: cachedPath) == nil)
    #expect(try Data(contentsOf: cachedURL) == bytes)
    var item = try bankSample(1)
    item.preprocessedPagePath = "diagram.png"
    let box = ExamNormalizedBox(x1: 0, y1: 0, x2: 1, y2: 1)
    item.figures = [ExamBankFigureAsset(box: box, cleanAssetPath: cachedPath), ExamBankFigureAsset(box: box)]
    let sheets = try await store.buildExportInputs(for: [item])
    try FileManager.default.removeItem(at: path)
    try FileManager.default.removeItem(at: cachedURL)
    #expect(sheets.first?.bankFigures[item.id]?.count == 2)
    #expect(try ExamWorksheetRenderer.renderPDFData(sheets: sheets).starts(with: Data("%PDF-".utf8)))
    let folder = try ExamDocumentExporter.exportCombinedMarkdownBundle(sheets: sheets, to: dir, basename: "试卷")
    let markdown = try String(contentsOf: folder.appending(path: "试卷-净题整理.md"), encoding: .utf8)
    #expect(markdown.contains("![配图 1](figures/fig-01.png)"))
    #expect(markdown.contains("![配图 2](figures/fig-02.png)"))
    let figures = try FileManager.default.contentsOfDirectory(at: folder.appending(path: "figures"), includingPropertiesForKeys: nil)
    #expect(figures.count == 2)
    let first = try #require(CGImageSourceCreateWithURL(folder.appending(path: "figures/fig-01.png") as CFURL, nil))
    #expect(CGImageSourceCreateImageAtIndex(first, 0, nil)?.width == 128)
}

@Test
func bankAccentUsesOnlyValidDesktopHexValues() {
    let fallback = ExamBankAppearance.color(from: nil)
    #expect(ExamBankAppearance.color(from: "#1F7A5C") == fallback)
    #expect(ExamBankAppearance.color(from: "#7C3AED") != fallback)
    #expect(ExamBankAppearance.color(from: "#7c3aed") == ExamBankAppearance.color(from: "#7C3AED"))
    for invalid in ["", "#123", "ffffff", "#zzzzzz", "#FF000000"] {
        #expect(ExamBankAppearance.color(from: invalid) == fallback)
    }
}

@Test(arguments: ["#FFFFFF", "#FEFDF8", "#F1FFF5", "#FFFF00", "#00FF00"])
func paleDesktopAccentKeepsButtonLabelsAndPaperControlsVisible(_ hex: String) {
    let contrast = XiaoyaAccentContrast(ExamBankAppearance.color(from: hex))
    #expect(contrast.onFill == XiaoyaPalette.ink)
    #expect(contrast.onPaper == XiaoyaPalette.ink)
    #expect(contrast.onMaterial == Color.primary)
}

@Test(arguments: ["#1F7A5C", "#2563EB", "#C26D1F", "#7C3AED", "#DC4C3E", "#0000FF", "#000000"])
func existingDesktopAccentsAndDarkColorsRetainTheirForegrounds(_ hex: String) {
    let accent = ExamBankAppearance.color(from: hex)
    let contrast = XiaoyaAccentContrast(accent)
    #expect(contrast.onFill == Color.white)
    #expect(contrast.onPaper == accent)
    #expect(contrast.onMaterial == accent)
}
