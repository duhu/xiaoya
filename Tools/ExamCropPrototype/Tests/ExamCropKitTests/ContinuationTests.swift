import CoreGraphics
import CoreText
import Foundation
import ImageIO
import PDFKit
import Testing
import UniformTypeIdentifiers
@testable import ExamCropKit

@Test func previewAndExportRetainThePixelsAfterTheSourceIsRemoved() throws {
    let context = try makeContext(width: 640, height: 480)
    context.setFillColor(red: 1, green: 0, blue: 0, alpha: 1)
    context.fill(CGRect(x: 0, y: 240, width: 640, height: 240))
    context.setFillColor(red: 0, green: 0, blue: 1, alpha: 1)
    context.fill(CGRect(x: 0, y: 0, width: 640, height: 240))

    let directory = FileManager.default.temporaryDirectory.appending(path: "exam-image-\(UUID())", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: directory) }
    let source = directory.appending(path: "source.jpg")
    let destination = try #require(CGImageDestinationCreateWithURL(source as CFURL, UTType.jpeg.identifier as CFString, 1, nil))
    CGImageDestinationAddImage(destination, try #require(context.makeImage()), nil)
    try #require(CGImageDestinationFinalize(destination))

    let page = try ExamCropDetector.scan(source)
    try FileManager.default.removeItem(at: source)
    let bottomPixel = try pixel(in: page.image, y: 470)
    #expect(bottomPixel[0] < 10 && bottomPixel[1] < 10 && bottomPixel[2] >= 245)

    let region = ExamRegion(number: 1, bounds: CGRect(x: 0, y: 0.5, width: 1, height: 0.5))
    let output = try page.export([region], to: directory, basename: "sample")
    let exported = output.appending(path: "01-第1题.png")
    let result = try #require(CGImageSourceCreateWithURL(exported as CFURL, nil))
    let crop = try #require(CGImageSourceCreateImageAtIndex(result, 0, nil))
    #expect(crop.width == 640 && crop.height == 240)
    let exportedPixel = try pixel(in: crop, y: 230)
    #expect(exportedPixel == bottomPixel)
}

@Test func stacksContinuationWithoutResizingEitherCrop() throws {
    let source = try makeContext(width: 8, height: 8)
    source.setFillColor(red: 1, green: 0, blue: 0, alpha: 1)
    source.fill(CGRect(x: 0, y: 4, width: 3, height: 4))
    source.setFillColor(red: 0, green: 0, blue: 1, alpha: 1)
    source.fill(CGRect(x: 4, y: 0, width: 4, height: 3))
    let page = ExamCropPage(image: try #require(source.makeImage()), regions: [], elapsed: 0)
    var region = ExamRegion(number: 8, bounds: CGRect(x: 0, y: 0, width: 0.375, height: 0.5))
    let ordinary = try #require(page.crop(region))
    #expect(ordinary.width == 3 && ordinary.height == 4)

    region.continuationBounds = CGRect(x: 0.5, y: 0.625, width: 0.5, height: 0.375)
    let joined = try #require(page.crop(region))
    #expect(joined.width == 4 && joined.height == 15)
    #expect(try pixel(in: joined, y: 0) == [255, 0, 0, 255])
    #expect(try pixel(in: joined, y: 4) == [255, 255, 255, 255])
    #expect(try pixel(in: joined, y: 14) == [0, 0, 255, 255])
}

@Test func downsampledPreviewKeepsUprightFullResolutionExport() throws {
    let directory = FileManager.default.temporaryDirectory.appending(path: "exam-large-\(UUID())", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: directory) }
    let file = directory.appending(path: "portrait.jpg")
    let context = try makeContext(width: 800, height: 3_200)
    let destination = try #require(CGImageDestinationCreateWithURL(file as CFURL, UTType.jpeg.identifier as CFString, 1, nil))
    CGImageDestinationAddImage(destination, try #require(context.makeImage()),
                               [kCGImagePropertyOrientation: 6] as CFDictionary)
    try #require(CGImageDestinationFinalize(destination))

    let page = try ExamCropDetector.scan(file)
    try FileManager.default.removeItem(at: file)
    #expect(page.imageSize == CGSize(width: 3_200, height: 800))
    #expect(page.previewImage.width == 2_400)
    #expect(page.previewImage.height == 600)

    let region = ExamRegion(number: 1, bounds: CGRect(x: 0, y: 0, width: 1, height: 0.5),
                            continuationBounds: CGRect(x: 0, y: 0.5, width: 1, height: 0.5))
    let preview = try #require(page.preview(region))
    #expect(preview.width == 640)
    #expect(preview.height < 640)
    let output = try page.export([region], to: directory, basename: "portrait")
    let exported = output.appending(path: "01-第1题.png")
    let source = try #require(CGImageSourceCreateWithURL(exported as CFURL, nil))
    let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
    #expect(image.width == 3_200)
    #expect(image.height == 824)
}

@Test func rejectsOversizedImageDimensionsBeforeScanning() throws {
    let file = FileManager.default.temporaryDirectory.appending(path: "exam-too-wide-\(UUID()).png")
    defer { try? FileManager.default.removeItem(at: file) }
    let context = try makeContext(width: 12_001, height: 8)
    let destination = try #require(CGImageDestinationCreateWithURL(file as CFURL, UTType.png.identifier as CFString, 1, nil))
    CGImageDestinationAddImage(destination, try #require(context.makeImage()), nil)
    try #require(CGImageDestinationFinalize(destination))

    do {
        _ = try ExamCropDetector.scan(file)
        Issue.record("Expected an oversized image error")
    } catch ExamCropError.imageTooLarge {
        // ImageIO provides dimensions without decoding the oversized image.
    }
}

@Test func linksRightColumnPrefixToThePreviousQuestion() throws {
    let context = try makeContext(width: 1000, height: 1300)
    context.setFillColor(gray: 1, alpha: 1)
    context.fill(CGRect(x: 0, y: 0, width: 1000, height: 1300))
    context.setFillColor(gray: 0, alpha: 1)
    let font = CTFontCreateWithName("Helvetica" as CFString, 29, nil)
    let textAttributes = [NSAttributedString.Key(kCTFontAttributeName as String): font]
    let lines: [(Int, Int, String)] = [
        (65, 130, "1. Read the first paragraph."),
        (80, 210, "Underline the key sentence."),
        (80, 400, "Give a reason for your choice."),
        (80, 570, "Use a complete sentence."),
        (80, 750, "Check your answer carefully."),
        (65, 1030, "2. (1) Add the numbers from"),
        (80, 1110, "the table and record"),
        (80, 1190, "the answer for this"),
        (565, 105, "group on the dotted line."),
        (550, 184, "(2) Compare the totals."),
        (565, 264, "Explain which is greater."),
        (550, 425, "3. Write a short summary."),
        (565, 525, "Include two useful details."),
        (565, 750, "Read it back to yourself."),
        (565, 1050, "Check your punctuation."),
    ]
    for (x, y, text) in lines {
        context.textPosition = CGPoint(x: x, y: 1300 - y)
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: textAttributes))
        CTLineDraw(line, context)
    }
    let file = FileManager.default.temporaryDirectory.appending(path: "exam-continuation-\(UUID()).png")
    defer { try? FileManager.default.removeItem(at: file) }
    let destination = try #require(CGImageDestinationCreateWithURL(file as CFURL, UTType.png.identifier as CFString, 1, nil))
    CGImageDestinationAddImage(destination, try #require(context.makeImage()), nil)
    try #require(CGImageDestinationFinalize(destination))

    let page = try ExamCropDetector.scan(file)
    #expect(page.regions.map(\.number) == [1, 2, 3])
    #expect(page.regions.filter { $0.continuationBounds != nil }.map(\.number) == [2])
    let linked = try #require(page.regions.first { $0.number == 2 })
    let following = try #require(page.regions.first { $0.number == 3 })
    let continuation = try #require(linked.continuationBounds)
    #expect(linked.bounds.minY > 0.7 && continuation.minY < 0.15)
    #expect(continuation.maxY <= following.bounds.minY)
    #expect(linked.needsReview)
}

private func makeContext(width: Int, height: Int) throws -> CGContext {
    let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
    return try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                 bytesPerRow: 0, space: space,
                                 bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue))
}

private func pixel(in image: CGImage, y: Int) throws -> [UInt8] {
    let section = try #require(image.cropping(to: CGRect(x: 0, y: y, width: 1, height: 1)))
    let context = try makeContext(width: 1, height: 1)
    context.draw(section, in: CGRect(x: 0, y: 0, width: 1, height: 1))
    let data = try #require(context.data)
    return Array(UnsafeBufferPointer(start: data.assumingMemoryBound(to: UInt8.self), count: 4))
}

@Test func retainsResetQuestionNumbersAcrossMajorSections() throws {
    let context = try makeContext(width: 900, height: 1200)
    context.setFillColor(gray: 1, alpha: 1)
    context.fill(CGRect(x: 0, y: 0, width: 900, height: 1200))
    context.setFillColor(gray: 0, alpha: 1)
    let font = CTFontCreateWithName("Helvetica" as CFString, 28, nil)
    let textAttributes = [NSAttributedString.Key(kCTFontAttributeName as String): font]
    let lines: [(Int, Int, String)] = [
        (60, 120, "Part A Multiple Choice"),
        (70, 210, "1. Choose the correct answer."),
        (90, 270, "A. Apple   B. Banana   C. Orange"),
        (70, 390, "2. Find the value of 1.5 plus 2.5."),
        (90, 450, "Show your work clearly below."),
        (60, 620, "Part B Short Answers"),
        (70, 720, "1) Write one complete sentence."),
        (90, 780, "Use clear handwriting on the line."),
        (70, 920, "2) Explain your reasoning step by step."),
        (90, 980, "Check the final result carefully."),
    ]
    for (x, y, text) in lines {
        context.textPosition = CGPoint(x: x, y: 1200 - y)
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: textAttributes))
        CTLineDraw(line, context)
    }
    let file = FileManager.default.temporaryDirectory.appending(path: "exam-sections-\(UUID()).png")
    defer { try? FileManager.default.removeItem(at: file) }
    let destination = try #require(CGImageDestinationCreateWithURL(file as CFURL, UTType.png.identifier as CFString, 1, nil))
    CGImageDestinationAddImage(destination, try #require(context.makeImage()), nil)
    try #require(CGImageDestinationFinalize(destination))

    let page = try ExamCropDetector.scan(file)
    #expect(page.regions.map(\.number) == [1, 2, 1, 2])
}

@Test func expandsQuestionBoundsToIncludeAdjacentDiagramWithoutText() throws {
    let context = try makeContext(width: 960, height: 900)
    context.setFillColor(gray: 1, alpha: 1)
    context.fill(CGRect(x: 0, y: 0, width: 960, height: 900))
    context.setFillColor(gray: 0, alpha: 1)
    let font = CTFontCreateWithName("Helvetica" as CFString, 28, nil)
    let textAttributes = [NSAttributedString.Key(kCTFontAttributeName as String): font]
    let lines: [(Int, Int, String)] = [
        (65, 160, "1. Find the area."),
        (85, 220, "See the figure."),
        (65, 560, "2. Solve the equation below."),
        (85, 620, "Write down each step."),
    ]
    for (x, y, text) in lines {
        context.textPosition = CGPoint(x: x, y: 900 - y)
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: textAttributes))
        CTLineDraw(line, context)
    }
    // Draw a large geometry triangle + box on the far right of question 1 (x: 620..880, no text!)
    context.setStrokeColor(gray: 0.1, alpha: 1)
    context.setLineWidth(5)
    context.stroke(CGRect(x: 620, y: 900 - 380, width: 260, height: 220))
    context.move(to: CGPoint(x: 620, y: 900 - 380))
    context.addLine(to: CGPoint(x: 880, y: 900 - 160))
    context.strokePath()

    let file = FileManager.default.temporaryDirectory.appending(path: "exam-diagram-\(UUID()).png")
    defer { try? FileManager.default.removeItem(at: file) }
    let destination = try #require(CGImageDestinationCreateWithURL(file as CFURL, UTType.png.identifier as CFString, 1, nil))
    CGImageDestinationAddImage(destination, try #require(context.makeImage()), nil)
    try #require(CGImageDestinationFinalize(destination))

    let page = try ExamCropDetector.scan(file)
    #expect(page.regions.map(\.number) == [1, 2])
    let q1 = try #require(page.regions.first)
    // Right edge must expand past 0.88 (845px / 960px) to include the right-side geometry diagram
    #expect(q1.bounds.maxX >= 0.88)
}

@Test func enhancesDimLowContrastExamPhotoForOCR() throws {
    let context = try makeContext(width: 900, height: 800)
    // Simulate a dim, shadowy phone photo (gray paper 0.48, dark gray ink 0.18)
    context.setFillColor(gray: 0.48, alpha: 1)
    context.fill(CGRect(x: 0, y: 0, width: 900, height: 800))
    context.setFillColor(gray: 0.16, alpha: 1)
    let font = CTFontCreateWithName("Helvetica" as CFString, 30, nil)
    let textAttributes: [NSAttributedString.Key: Any] = [
        NSAttributedString.Key(kCTFontAttributeName as String): font,
        NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: 0.16, alpha: 1),
    ]
    let lines: [(Int, Int, String)] = [
        (70, 180, "1. Read the passage carefully."),
        (90, 240, "Answer the questions below."),
        (70, 480, "2. Write a short conclusion."),
        (90, 540, "Check spelling and grammar."),
    ]
    for (x, y, text) in lines {
        context.textPosition = CGPoint(x: x, y: 800 - y)
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: textAttributes))
        CTLineDraw(line, context)
    }
    let img = try #require(context.makeImage())
    let data = NSMutableData()
    let destination = try #require(CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil))
    CGImageDestinationAddImage(destination, img, nil)
    try #require(CGImageDestinationFinalize(destination))

    let page = try ExamCropDetector.scan(data: data as Data)
    #expect(page.regions.map(\.number) == [1, 2])
}

@Test func cloudCutEndpointDerivationAndDocumentDecoding() throws {
    let extractURL = try #require(URL(string: "http://127.0.0.1:8087/api/v1/device/models/exam/extract"))
    let cutURL = try #require(ExamVLMExtractor.cutEndpointURL(from: extractURL))
    #expect(cutURL.absoluteString == "http://127.0.0.1:8087/api/v1/device/models/exam/cut")

    let unrelated = try #require(URL(string: "http://127.0.0.1:8087/api/v1/device/models"))
    #expect(ExamVLMExtractor.cutEndpointURL(from: unrelated) == nil)

    let json = """
    {
      "modelName": "阿里云教育 OCR",
      "modelId": "RecognizeEduPaperCut",
      "durationMs": 847,
      "regions": [
        {
          "number": 1,
          "bounds": {"x1": 0.02, "y1": 0.14, "x2": 0.40, "y2": 0.30},
          "continuationBounds": null
        },
        {
          "number": 2,
          "bounds": {"x1": 0.03, "y1": 0.72, "x2": 0.45, "y2": 0.94},
          "continuationBounds": {"x1": 0.50, "y1": 0.10, "x2": 0.95, "y2": 0.28}
        }
      ]
    }
    """
    let decoded = try JSONDecoder().decode(ExamCloudCutDocument.self, from: Data(json.utf8))
    #expect(decoded.modelName == "阿里云教育 OCR")
    #expect(decoded.durationMs == 847)
    let regions = decoded.examRegions
    #expect(regions.count == 2)
    #expect(regions[0].number == 1)
    #expect(abs(regions[0].bounds.minX - 0.02) < 0.0001)
    #expect(abs(regions[0].bounds.width - 0.38) < 0.0001)
    #expect(regions[0].continuationBounds == nil)
    #expect(regions[1].number == 2)
    let cont = try #require(regions[1].continuationBounds)
    #expect(abs(cont.minX - 0.50) < 0.0001)
    #expect(abs(cont.height - 0.18) < 0.0001)
}

@Test func singleRegionFigureRemapAndMultiPageCombinedExport() throws {
    // 1. Verify region-local figure box remaps accurately into full-page coordinates
    let regionRect = CGRect(x: 0.10, y: 0.20, width: 0.40, height: 0.30)
    let localFig = ExamNormalizedBox(x1: 0.25, y1: 0.50, x2: 0.75, y2: 1.00)
    let mapped = ExamVLMExtractor.remapRegionBox(localFig, inside: regionRect)
    #expect(abs(mapped.x1 - 0.20) < 0.0001)
    #expect(abs(mapped.y1 - 0.35) < 0.0001)
    #expect(abs(mapped.x2 - 0.40) < 0.0001)
    #expect(abs(mapped.y2 - 0.50) < 0.0001)

    // 2. Verify QR code generation works natively
    let qr = ExamCastNetworkHelper.makeQRCodeImage(from: "http://10.0.0.2:19821/scan", size: 160)
    #expect(qr != nil)

    // 3. Verify combined multi-page Markdown & A4 PDF export
    let ctx = try makeContext(width: 200, height: 200)
    ctx.setFillColor(red: 0.2, green: 0.6, blue: 0.4, alpha: 1)
    ctx.fill(CGRect(x: 0, y: 0, width: 200, height: 200))
    let img = try #require(ctx.makeImage())
    let page1 = ExamCropPage(image: img, regions: [], elapsed: 0.1)
    let page2 = ExamCropPage(image: img, regions: [], elapsed: 0.1)

    let doc1 = ExamExtractedDocument(
        modelName: "test", modelId: "m", durationMs: 500, passages: [],
        questions: [ExamExtractedQuestion(id: "q1", section: "一", sectionTitle: "计算", number: "1", type: "计算题", stem: "7-5=____", figureBoxes: [mapped])]
    )
    let doc2 = ExamExtractedDocument(
        modelName: "test", modelId: "m", durationMs: 500, passages: [],
        questions: [ExamExtractedQuestion(id: "q2", section: "二", sectionTitle: "应用", number: "5", type: "应用题", stem: "____+____=____")]
    )

    let tmpDir = FileManager.default.temporaryDirectory.appending(path: "exam-multi-\(UUID())", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: tmpDir) }

    let sheets = [
        ExamDocumentExporter.ExportSheetInput(title: "正面", page: page1, document: doc1),
        ExamDocumentExporter.ExportSheetInput(title: "反面", page: page2, document: doc2),
    ]
    let mdBundle = try ExamDocumentExporter.exportCombinedMarkdownBundle(sheets: sheets, to: tmpDir, basename: "单元卷")
    let mdText = try String(contentsOf: mdBundle.appending(path: "单元卷-净题整理.md"), encoding: .utf8)
    #expect(mdText.contains("第 1 页 · 正面"))
    #expect(mdText.contains("第 2 页 · 反面"))
    #expect(mdText.contains("7-5=____"))
    #expect(mdText.contains("____+____=____"))
    #expect(FileManager.default.fileExists(atPath: mdBundle.appending(path: "figures/fig-01.png").path))

    let pdfURL = try ExamDocumentExporter.exportCombinedPrintableA4PDF(sheets: sheets, to: tmpDir, basename: "单元卷")
    let pdfSize = try FileManager.default.attributesOfItem(atPath: pdfURL.path)[.size] as? Int ?? 0
    #expect(pdfSize > 1000)
}

@Test func figureCleanerWhitensGrayPaperAndRemovesRedInk() throws {
    // Draw a simulated dim phone photo: gray paper (0.80, 0.78, 0.74), dark blue ink shape, and bright red teacher check
    let ctx = try makeContext(width: 120, height: 100)
    ctx.setFillColor(red: 0.80, green: 0.78, blue: 0.74, alpha: 1)
    ctx.fill(CGRect(x: 0, y: 0, width: 120, height: 100))
    // Dark illustration block
    ctx.setFillColor(red: 0.15, green: 0.35, blue: 0.65, alpha: 1)
    ctx.fill(CGRect(x: 30, y: 30, width: 30, height: 30))
    // Bright red teacher pen stroke
    ctx.setFillColor(red: 0.90, green: 0.12, blue: 0.12, alpha: 1)
    ctx.fill(CGRect(x: 75, y: 35, width: 18, height: 18))
    let raw = try #require(ctx.makeImage())

    // 1. Color white-paper mode without trimming: background paper becomes pure white while blue block stays colored
    let whitened = ExamFigureCleaner.clean(
        raw,
        options: ExamFigureCleanOptions(mode: .colorWhitePaper, removeRedInk: true, autoTrimWhiteMargins: false)
    )
    let cornerPixel = try pixel(in: whitened, y: 5)
    #expect(cornerPixel[0] >= 250 && cornerPixel[1] >= 250 && cornerPixel[2] >= 250)

    // Red check region should be lifted close to white when removeRedInk == true
    let redCheckData = try pixelAt(in: whitened, x: 84, y: 55)
    #expect(redCheckData[0] >= 235 && redCheckData[1] >= 235 && redCheckData[2] >= 235)

    // 2. Auto-trim should shrink the wide gray margins tightly around the ink
    let trimmed = ExamFigureCleaner.clean(
        raw,
        options: ExamFigureCleanOptions(mode: .colorWhitePaper, removeRedInk: true, autoTrimWhiteMargins: true)
    )
    #expect(trimmed.width < raw.width && trimmed.height < raw.height)
}

@Test func worksheetRendererParsesArithmeticGridAndGeneratesMultiPageA4PDF() throws {
    let grid = try #require(ExamWorksheetRenderer.parseArithmeticGrid(
        stem: "算一算。9-5=____ 7-0=____ 5+3=____ 8-7=____ 6-1=____ 8-4=____"
    ))
    #expect(grid.leadIn == "算一算。")
    #expect(grid.equations.count == 6)
    #expect(grid.columns == 3)

    let ctx = try makeContext(width: 220, height: 180)
    ctx.setFillColor(red: 0.82, green: 0.80, blue: 0.77, alpha: 1)
    ctx.fill(CGRect(x: 0, y: 0, width: 220, height: 180))
    ctx.setFillColor(red: 0.12, green: 0.45, blue: 0.30, alpha: 1)
    ctx.fill(CGRect(x: 40, y: 40, width: 120, height: 100))
    let img = try #require(ctx.makeImage())
    let page = ExamCropPage(image: img, regions: [], elapsed: 0.05)

    let questions = [
        ExamExtractedQuestion(
            id: "q1", section: "第1关", sectionTitle: "练速度", number: "3", type: "计算题",
            stem: "9-5=____ 7-0=____ 5+3=____ 8-7=____ 6-1=____ 8-4=____"
        ),
        ExamExtractedQuestion(
            id: "q2", section: "第1关", sectionTitle: "练速度", number: "4", type: "应用题",
            stem: "先把故事填完整，再写算式。绳子上原来有（ ）件衣服，吹落了（ ）件，还剩（ ）件。",
            figureBoxes: [ExamNormalizedBox(x1: 0.1, y1: 0.1, x2: 0.9, y2: 0.9)]
        ),
        ExamExtractedQuestion(
            id: "q3", section: "第2关", sectionTitle: "选择", number: "8", type: "选择题",
            stem: "下列算式得数是 5 的是（ ）。",
            options: ["A. 7-1", "B. 8-3", "C. 9-2", "D. 6-4"]
        ),
    ]
    let doc = ExamExtractedDocument(modelName: "test", modelId: "m", durationMs: 300, passages: [], questions: questions)
    let input = ExamDocumentExporter.ExportSheetInput(title: "减法练习", page: page, document: doc)

    let opts = ExamWorksheetOptions(
        title: "一年级数学 · 错题重做练习卷",
        density: .juniorLarge,
        renumberSequentially: true,
        showOriginalNumberBadge: true,
        grouping: .byType,
        showHeaderInfoLine: true,
        figureOptions: ExamFigureCleanOptions(mode: .colorWhitePaper, removeRedInk: false, autoTrimWhiteMargins: true)
    )
    let pdfData = try ExamWorksheetRenderer.renderPDFData(sheets: [input], options: opts)
    #expect(pdfData.count > 2_000)
    #expect(String(data: pdfData.prefix(5), encoding: .ascii) == "%PDF-")
}

private func pixelAt(in image: CGImage, x: Int, y: Int) throws -> [UInt8] {
    var data = [UInt8](repeating: 0, count: 4)
    let context = try #require(CGContext(
        data: &data, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ))
    context.draw(image, in: CGRect(x: -x, y: -(image.height - 1 - y), width: image.width, height: image.height))
    return data
}

@Test func cropFigurePreviewUsesPreviewResolutionWhileExportUsesFullResolution() throws {
    let context = try makeContext(width: 3_200, height: 800)
    context.setFillColor(red: 0.2, green: 0.5, blue: 0.8, alpha: 1)
    context.fill(CGRect(x: 0, y: 0, width: 3_200, height: 800))
    let img = try #require(context.makeImage())
    let data = NSMutableData()
    let dest = try #require(CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil))
    CGImageDestinationAddImage(dest, img, nil)
    try #require(CGImageDestinationFinalize(dest))

    let page = try ExamCropDetector.loadFast(data: data as Data)
    #expect(page.previewImage.width == 1_800)
    #expect(page.imageSize.width == 3_200)

    let box = ExamNormalizedBox(x1: 0.2, y1: 0.2, x2: 0.7, y2: 0.7)
    let previewCrop = try #require(ExamDocumentExporter.cropFigurePreview(box, from: page))
    #expect(previewCrop.width == 900 && previewCrop.height == 225)

    let fullCrop = try #require(ExamDocumentExporter.cropFigure(box, from: page))
    #expect(fullCrop.width == 1_600 && fullCrop.height == 400)
}

@Test func scanExistingPreservesCoordinateSpaceWhenRectificationIsDisabled() throws {
    let context = try makeContext(width: 1_000, height: 1_200)
    // Dark desk background with an inset white exam sheet so document segmentation could trigger
    context.setFillColor(red: 0.15, green: 0.12, blue: 0.10, alpha: 1)
    context.fill(CGRect(x: 0, y: 0, width: 1_000, height: 1_200))
    context.setFillColor(gray: 0.96, alpha: 1)
    context.fill(CGRect(x: 110, y: 120, width: 780, height: 960))
    context.setFillColor(gray: 0.05, alpha: 1)
    let font = CTFontCreateWithName("Helvetica" as CFString, 28, nil)
    let attrs = [NSAttributedString.Key(kCTFontAttributeName as String): font]
    let lines: [(Int, Int, String)] = [
        (160, 260, "1. Calculate the sum of 12 and 18."),
        (180, 320, "Write your answer clearly below."),
        (160, 560, "2. Compare the two rectangles."),
        (180, 620, "Explain which perimeter is larger."),
    ]
    for (x, y, text) in lines {
        context.textPosition = CGPoint(x: x, y: 1_200 - y)
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attrs))
        CTLineDraw(line, context)
    }
    let img = try #require(context.makeImage())
    let data = NSMutableData()
    let dest = try #require(CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil))
    CGImageDestinationAddImage(dest, img, nil)
    try #require(CGImageDestinationFinalize(dest))

    let fastPage = try ExamCropDetector.loadFast(data: data as Data)
    let aligned = try ExamCropDetector.scan(existing: fastPage, allowPerspectiveRectification: false)
    #expect(aligned.didRectifyPerspective == false)
    #expect(aligned.imageSize == fastPage.imageSize)
    #expect(aligned.regions.map(\.number) == [1, 2])
}

@Test func duplicateVLMIdsDecodeSafelyAndMultiPagePassagesDoNotCollide() throws {
    let rawJSON = """
    {
      "modelName": "test-vlm",
      "modelId": "vlm-1",
      "durationMs": 420,
      "passages": [
        {"id": "p1", "section": "一", "title": "重复材料A", "content": "材料正文第一段。"},
        {"id": "p1", "section": "一", "title": "重复材料B", "content": "材料正文第二段。"}
      ],
      "questions": [
        {"id": "q1", "section": "一", "sectionTitle": "阅读", "number": "1", "type": "阅读理解", "stem": "请概括主旨。", "passageId": "p1"},
        {"id": "q1", "section": "一", "sectionTitle": "阅读", "number": "2", "type": "阅读理解", "stem": "请写出感悟。", "passageId": "p1"}
      ]
    }
    """
    let decoded = try JSONDecoder().decode(ExamExtractedDocument.self, from: Data(rawJSON.utf8))
    #expect(Set(decoded.passages.map(\.id)).count == 2)
    #expect(Set(decoded.questions.map(\.id)).count == 2)

    let ctx = try makeContext(width: 200, height: 200)
    ctx.setFillColor(gray: 0.9, alpha: 1)
    ctx.fill(CGRect(x: 0, y: 0, width: 200, height: 200))
    let page = ExamCropPage(image: try #require(ctx.makeImage()), regions: [], elapsed: 0.01)

    // Both pages independently use passage id "p1" — and sheet 1 even contains a duplicate "p1" entry
    let doc1 = ExamExtractedDocument(
        modelName: "test", modelId: "m", durationMs: 100,
        passages: [
            ExamExtractedPassage(id: "p1", title: "第一页古诗", content: "床前明月光，疑是地上霜。"),
            ExamExtractedPassage(id: "p1", title: "重复项", content: "应安全去重不崩溃。")
        ],
        questions: [
            ExamExtractedQuestion(id: "q1", number: "1", type: "阅读理解", stem: "这首诗表达了什么情感？", passageId: "p1")
        ]
    )
    let doc2 = ExamExtractedDocument(
        modelName: "test", modelId: "m", durationMs: 100,
        passages: [
            ExamExtractedPassage(id: "p1", title: "第二页短文", content: "春风又绿江南岸，明月何时照我还。")
        ],
        questions: [
            ExamExtractedQuestion(id: "q2", number: "2", type: "阅读理解", stem: "句中哪个字用得最传神？", passageId: "p1")
        ]
    )

    let sheets = [
        ExamDocumentExporter.ExportSheetInput(title: "第1页", page: page, document: doc1),
        ExamDocumentExporter.ExportSheetInput(title: "第2页", page: page, document: doc2)
    ]

    let pdfData = try ExamWorksheetRenderer.renderPDFData(sheets: sheets)
    let pdfDoc = try #require(PDFDocument(data: pdfData))
    let fullText = (0..<pdfDoc.pageCount).compactMap { pdfDoc.page(at: $0)?.string }.joined(separator: "\n")
    #expect(fullText.contains("第一页古诗"))
    #expect(fullText.contains("第二页短文"))
    #expect(fullText.contains("春风又绿江南岸"))

    let tmpDir = FileManager.default.temporaryDirectory.appending(path: "exam-dup-passages-\(UUID())", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: tmpDir) }
    let mdBundle = try ExamDocumentExporter.exportCombinedMarkdownBundle(sheets: sheets, to: tmpDir, basename: "双页阅读")
    let mdText = try String(contentsOf: mdBundle.appending(path: "双页阅读-净题整理.md"), encoding: .utf8)
    #expect(mdText.contains("第一页古诗"))
    #expect(mdText.contains("第二页短文"))
}

@Test func oversizedPassageAndQuestionPaginateCleanlyAcrossMultipleA4Pages() throws {
    let ctx = try makeContext(width: 300, height: 220)
    ctx.setFillColor(red: 0.92, green: 0.92, blue: 0.90, alpha: 1)
    ctx.fill(CGRect(x: 0, y: 0, width: 300, height: 220))
    ctx.setFillColor(red: 0.1, green: 0.3, blue: 0.5, alpha: 1)
    ctx.fill(CGRect(x: 30, y: 30, width: 240, height: 160))
    let page = ExamCropPage(image: try #require(ctx.makeImage()), regions: [], elapsed: 0.01)

    let repeatedParagraph = String(
        repeating: "这是一段用于测试超长阅读理解材料自动分页的示例文字，确保单段高度超过一页 A4 纸正文区域时不会溢出截断。",
        count: 35
    )
    let longPassageContent = "【开头段落】\n" + repeatedParagraph + "\n【结尾落款】"
    let longStem = "【超长题首】" + String(repeating: "请认真观察下方多幅实验示意图并写出完整推理过程。", count: 18) + "【超长题尾】"
    let fiveFigures = Array(repeating: ExamNormalizedBox(x1: 0.05, y1: 0.05, x2: 0.95, y2: 0.95), count: 5)

    let doc = ExamExtractedDocument(
        modelName: "test", modelId: "m", durationMs: 100,
        passages: [ExamExtractedPassage(id: "p_long", title: "长阅读材料", content: longPassageContent)],
        questions: [
            ExamExtractedQuestion(
                id: "q_huge",
                number: "1",
                type: "解答题",
                stem: longStem,
                options: ["A. 选项一验证分页完整性", "B. 选项二验证分页完整性", "C. 选项三验证分页完整性", "D. 选项四验证分页完整性"],
                passageId: "p_long",
                figureBoxes: fiveFigures
            )
        ]
    )

    let input = ExamDocumentExporter.ExportSheetInput(title: "超长测试", page: page, document: doc)
    let pdfData = try ExamWorksheetRenderer.renderPDFData(
        sheets: [input],
        options: ExamWorksheetOptions(title: "超长分页验收卷", density: .juniorLarge)
    )
    let pdfDoc = try #require(PDFDocument(data: pdfData))
    #expect(pdfDoc.pageCount >= 3)

    let combinedText = (0..<pdfDoc.pageCount).compactMap { pdfDoc.page(at: $0)?.string }.joined(separator: "\n")
    #expect(combinedText.contains("【开头段落】"))
    #expect(combinedText.contains("【结尾落款】"))
    #expect(combinedText.contains("【超长题首】"))
    #expect(combinedText.contains("【超长题尾】"))
    #expect(combinedText.contains("共 \(pdfDoc.pageCount) 页"))
}

@Test func continuationRegionRemapsFiguresIntoPrimaryAndContinuationBounds() throws {
    let region = ExamRegion(
        number: 6,
        bounds: CGRect(x: 0.05, y: 0.70, width: 0.40, height: 0.25),
        continuationBounds: CGRect(x: 0.55, y: 0.05, width: 0.40, height: 0.25)
    )
    let pageSize = CGSize(width: 1_000, height: 1_000)

    // Stacked height = 250 + 8 + 250 = 508, width = 400
    let topFig = try #require(ExamVLMExtractor.remapRegionBox(
        ExamNormalizedBox(x1: 0.25, y1: 0.10, x2: 0.75, y2: 0.40),
        for: region,
        pageSize: pageSize
    ))
    #expect(topFig.x1 >= 0.14 && topFig.x2 <= 0.36)
    #expect(topFig.y1 >= 0.74 && topFig.y2 <= 0.92)

    let bottomFig = try #require(ExamVLMExtractor.remapRegionBox(
        ExamNormalizedBox(x1: 0.25, y1: 0.60, x2: 0.75, y2: 0.90),
        for: region,
        pageSize: pageSize
    ))
    #expect(bottomFig.x1 >= 0.64 && bottomFig.x2 <= 0.86)
    #expect(bottomFig.y1 >= 0.08 && bottomFig.y2 <= 0.28)
}

@Test func regionMatcherDisambiguatesResetQuestionNumbersAcrossSections() throws {
    let sec1Q1Region = ExamRegion(number: 1, bounds: CGRect(x: 0.05, y: 0.10, width: 0.85, height: 0.15))
    let sec1Q2Region = ExamRegion(number: 2, bounds: CGRect(x: 0.05, y: 0.28, width: 0.85, height: 0.15))
    let sec2Q1Region = ExamRegion(number: 1, bounds: CGRect(x: 0.05, y: 0.60, width: 0.85, height: 0.18))
    let allRegions = [sec1Q1Region, sec1Q2Region, sec2Q1Region]

    // Case 1: With VLM questionBox geometry
    let q1Sec1 = ExamExtractedQuestion(
        id: "s1_q1", section: "一", number: "1", stem: "一、第1题原文",
        questionBox: ExamNormalizedBox(x1: 0.05, y1: 0.10, x2: 0.90, y2: 0.25)
    )
    let q2Sec1 = ExamExtractedQuestion(
        id: "s1_q2", section: "一", number: "2", stem: "一、第2题原文",
        questionBox: ExamNormalizedBox(x1: 0.05, y1: 0.28, x2: 0.90, y2: 0.43)
    )
    let q1Sec2 = ExamExtractedQuestion(
        id: "s2_q1", section: "二", number: "1", stem: "二、第1题旧文",
        questionBox: ExamNormalizedBox(x1: 0.05, y1: 0.60, x2: 0.90, y2: 0.78)
    )
    let existing = ExamExtractedDocument(
        modelName: "test", modelId: "m", durationMs: 200,
        passages: [],
        questions: [q1Sec1, q2Sec1, q1Sec2]
    )

    #expect(ExamRegionMatcher.matchQuestionIndex(for: sec2Q1Region, in: existing.questions, allRegions: allRegions) == 2)
    #expect(ExamRegionMatcher.matchRegionIndex(for: q1Sec2, in: allRegions, allQuestions: existing.questions) == 2)

    let replacement = ExamExtractedDocument(
        modelName: "test", modelId: "m", durationMs: 120,
        passages: [],
        questions: [
            ExamExtractedQuestion(
                id: "reg_new", section: "二", number: "1", stem: "二、第1题新提",
                questionBox: ExamNormalizedBox(rect: sec2Q1Region.bounds)
            )
        ]
    )
    let merged = ExamRegionMatcher.mergeSingleRegionExtraction(
        existing: existing,
        partial: replacement,
        for: sec2Q1Region,
        allRegions: allRegions
    )
    #expect(merged.questions.count == 3)
    #expect(merged.questions[0].stem == "一、第1题原文")
    #expect(merged.questions[1].stem == "一、第2题原文")
    #expect(merged.questions[2].stem == "二、第1题新提")

    // Case 2: Without questionBox geometry (falls back to occurrence rank)
    let noBoxQuestions = [
        ExamExtractedQuestion(id: "nb_1", section: "一", number: "1", stem: "A"),
        ExamExtractedQuestion(id: "nb_2", section: "一", number: "2", stem: "B"),
        ExamExtractedQuestion(id: "nb_3", section: "二", number: "1", stem: "C"),
    ]
    #expect(ExamRegionMatcher.matchQuestionIndex(for: sec1Q1Region, in: noBoxQuestions, allRegions: allRegions) == 0)
    #expect(ExamRegionMatcher.matchQuestionIndex(for: sec2Q1Region, in: noBoxQuestions, allRegions: allRegions) == 2)
    #expect(ExamRegionMatcher.matchRegionIndex(for: noBoxQuestions[2], in: allRegions, allQuestions: noBoxQuestions) == 2)
}

@Test func chunkedTransferEncodingDecodesMultiChunkAndRejectsOversizedOrMalformed() {
    let valid = Data("5\r\nHello\r\n6;ext=1\r\n World\r\n0\r\n\r\n".utf8)
    #expect(ExamCastLANServer.decodeChunkedBody(valid, maxBytes: 64) == .complete(Data("Hello World".utf8)))

    let incomplete = Data("5\r\nHel".utf8)
    #expect(ExamCastLANServer.decodeChunkedBody(incomplete, maxBytes: 64) == .incomplete)

    #expect(ExamCastLANServer.decodeChunkedBody(valid, maxBytes: 8) == .payloadTooLarge)

    let malformed = Data("ZZ\r\nabc\r\n".utf8)
    #expect(ExamCastLANServer.decodeChunkedBody(malformed, maxBytes: 64) == .malformed)
}
