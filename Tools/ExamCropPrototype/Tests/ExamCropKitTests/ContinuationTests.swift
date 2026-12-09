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
        count: 65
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

@Test func volcMarkCredentialsAndWireDecodingWorkWithDocQuirks() throws {
    #expect(ExamVolcMarkClient.credentials(env: [:], defaults: nil) == nil)
    let creds = try #require(ExamVolcMarkClient.credentials(env: [
        "XIAOYA_VOLC_MARK_API_KEY": "ak-demo",
        "XIAOYA_VOLC_MARK_BOT_ID": "7662576113400022566",
        "XIAOYA_VOLC_MARK_BASE_URL": "http://127.0.0.1:8087/api/v1/device/models/exam/mark/"
    ], defaults: nil))
    #expect(creds.submitURL.absoluteString == "http://127.0.0.1:8087/api/v1/device/models/exam/mark/submit")
    #expect(creds.queryURL.absoluteString == "http://127.0.0.1:8087/api/v1/device/models/exam/mark/query")

    // Verify UserDefaults UI config storage takes precedence, respects enabled flag, and clears cleanly
    let suiteName = "cn.pang.xiaoya.exam-crop.test.\(UUID().uuidString)"
    let isolatedDefaults = try #require(UserDefaults(suiteName: suiteName))
    defer { isolatedDefaults.removePersistentDomain(forName: suiteName) }

    ExamVolcMarkClient.saveConfig(
        ExamVolcMarkConfig(enabled: true, apiKey: " ui-key ", botId: " 998877 ", enableCrossJudge: true),
        defaults: isolatedDefaults
    )
    let uiCreds = try #require(ExamVolcMarkClient.credentials(env: [:], defaults: isolatedDefaults))
    #expect(uiCreds.apiKey == "ui-key")
    #expect(uiCreds.botId == "998877")

    ExamVolcMarkClient.saveConfig(
        ExamVolcMarkConfig(enabled: false, apiKey: "ui-key", botId: "998877"),
        defaults: isolatedDefaults
    )
    #expect(ExamVolcMarkClient.credentials(env: [:], defaults: isolatedDefaults) == nil)

    ExamVolcMarkClient.clearSavedConfig(defaults: isolatedDefaults)
    #expect(ExamVolcMarkClient.loadSavedConfig(defaults: isolatedDefaults).apiKey.isEmpty)

    // Mirrors the real Volcengine HomeWorkMarkQuery response including lowercase "id" and "Id",
    // cross-column merging, background figure filtering, and LaTeX math prettification.
    let queryJSON = """
    {
      "ResponseMetadata": {
        "RequestId": "req-1",
        "Action": "HomeWorkMarkQuery",
        "Version": "2026-01-01",
        "Service": "ask_echo",
        "Region": "China-North"
      },
      "Result": {
        "task_id": "task-123",
        "preprocessed_image_url": "https://example.com/dewarped.jpg",
        "status": "success",
        "subject_type": 2,
        "department_type": 2,
        "orientation": 0,
        "dewarp_streangth": 0.13,
        "usage": {
          "prompt_tokens": 3254,
          "completion_tokens": 313,
          "total_tokens": 3567
        },
        "mark_results": [
          {
            "mark_id": "m1",
            "finish": true,
            "mark_points": [
              {"x": 100, "y": 100}, {"x": 500, "y": 100},
              {"x": 500, "y": 300}, {"x": 100, "y": 300}
            ],
            "answer_results": [
              {
                "id": 0,
                "answer_points": [
                  {"x": 200, "y": 200}, {"x": 240, "y": 200},
                  {"x": 240, "y": 240}, {"x": 200, "y": 240}
                ],
                "correct": true
              }
            ],
            "solution": "答案为\\\\(\\\\boldsymbol{C}\\\\)。",
            "cross_question": false,
            "question_type": 1,
            "ocr_result": {
              "page_text": "1.下列各数",
              "machine_lines": [
                {"line_text": "1. 下列各数：$3.14159,\\\\pi,\\\\frac{\\\\sqrt{5}}{2}$ 中无理数个数为()", "line_type": 0},
                {"line_text": "A. 1   B. 2   C. 3   D. 4", "line_type": 0}
              ]
            },
            "figure_detection_result": [
              {"class_name": 11, "figure_points": [{"x": 0, "y": 0}, {"x": 1000, "y": 1000}], "score": 0.99},
              {"class_name": 7, "figure_points": [{"x": 350, "y": 120}, {"x": 480, "y": 220}], "score": 0.92}
            ]
          },
          {
            "mark_id": "m2_left",
            "finish": true,
            "mark_points": [
              {"x": 50, "y": 700}, {"x": 450, "y": 700},
              {"x": 450, "y": 950}, {"x": 50, "y": 950}
            ],
            "answer_results": [
              {
                "Id": 1,
                "answer_points": [
                  {"x": 600, "y": 150}, {"x": 700, "y": 150},
                  {"x": 700, "y": 200}, {"x": 600, "y": 200}
                ],
                "correct": false
              }
            ],
            "solution": "计算错误，应为 3 \\\\times 4 = 12。",
            "cross_question": true,
            "cross_mark_id": ["m2_left", "m2_right"],
            "question_type": 5,
            "ocr_result": {
              "machine_lines": [
                {"line_text": "2、计算：3 \\\\times 4 = ____", "line_type": 0}
              ]
            }
          },
          {
            "mark_id": "m2_right",
            "finish": true,
            "mark_points": [
              {"x": 550, "y": 100}, {"x": 950, "y": 100},
              {"x": 950, "y": 250}, {"x": 550, "y": 250}
            ],
            "answer_results": [
              {
                "Id": 1,
                "answer_points": [
                  {"x": 600, "y": 150}, {"x": 700, "y": 150},
                  {"x": 700, "y": 200}, {"x": 600, "y": 200}
                ],
                "correct": false
              }
            ],
            "solution": "计算错误，应为 3 \\\\times 4 = 12。",
            "cross_question": true,
            "cross_mark_id": ["m2_left", "m2_right"],
            "question_type": 5,
            "ocr_result": {
              "machine_lines": [
                {"line_text": "2、计算：3 \\\\times 4 = ____", "line_type": 0}
              ]
            }
          }
        ]
      }
    }
    """

    let envelope = try JSONDecoder().decode(
        ExamVolcMarkClient.VolcAPIEnvelope<ExamVolcMarkClient.VolcQueryResult>.self,
        from: Data(queryJSON.utf8)
    )
    let result = try #require(envelope.result)
    #expect(result.dewarpStrength == 0.13)

    let converted = ExamVolcMarkClient.convertToWorkbenchModels(
        markResults: result.markResults ?? [],
        imageSize: CGSize(width: 1_000, height: 1_000),
        subjectType: result.subjectType,
        departmentType: result.departmentType,
        usage: result.usage,
        durationMs: 4_200,
        applyWrongOnlyDefault: true
    )

    // Cross-column pair merged into 1 logical question -> 2 total questions/regions
    #expect(converted.regions.count == 2)
    #expect(converted.document.questions.count == 2)
    #expect(converted.document.subjectName == "数学")
    #expect(converted.document.departmentName == "初中")
    #expect(converted.document.totalTokens == 3_567)

    let q1 = converted.document.questions[0]
    #expect(q1.number == "1")
    #expect(q1.type == "选择题")
    #expect(q1.gradingStatus == .correct)
    #expect(q1.isIncluded == false) // Auto-deselected because q2 is wrong
    #expect(q1.stem.contains("√5/2"))
    #expect(q1.stem.contains("π"))
    #expect(q1.options == ["A. 1", "B. 2", "C. 3", "D. 4"])
    #expect(q1.figureBoxes.count == 1) // Background class 11 filtered out
    #expect(q1.solution == "答案为C。")

    let r2 = converted.regions[1]
    #expect(r2.number == 2)
    #expect(r2.continuationBounds != nil)
    #expect(abs((r2.continuationBounds?.minX ?? 0) - 0.55) < 0.001)

    let q2 = converted.document.questions[1]
    #expect(q2.gradingStatus == .wrong)
    #expect(q2.isIncluded == true) // Wrong question auto-selected
    #expect(q2.stem == "计算：3 × 4 = ____")
    #expect(q2.answerMarks.count == 1 && q2.answerMarks[0].isCorrect == false)
}

@Test func volcSpatialReconstructorFiltersFigureTicksRestoresBlanksAndFormatsSolution() throws {
    // 1. Reproduce number-line question: printed ticks 0..6 inside figure box + stray "。" + display math solution
    let numberLineFig = CGRect(x: 40, y: 120, width: 600, height: 110)
    let ocr1 = ExamVolcMarkClient.VolcOcrResult(
        pageText: nil,
        machineLines: [
            .init(lineText: "1. 画一画，算一算。", lineType: 0, linePoints: [
                .init(x: 40, y: 40), .init(x: 260, y: 40), .init(x: 260, y: 72), .init(x: 40, y: 72)
            ], score: 0.99),
            .init(lineText: "。", lineType: 0, linePoints: [
                .init(x: 280, y: 80), .init(x: 290, y: 80), .init(x: 290, y: 92), .init(x: 280, y: 92)
            ], score: 0.7),
            .init(lineText: "0", lineType: 0, linePoints: [
                .init(x: 50, y: 195), .init(x: 70, y: 195), .init(x: 70, y: 225), .init(x: 50, y: 225)
            ], score: 0.99),
            .init(lineText: "1", lineType: 0, linePoints: [
                .init(x: 110, y: 195), .init(x: 130, y: 195), .init(x: 130, y: 225), .init(x: 110, y: 225)
            ], score: 0.99),
            .init(lineText: "2", lineType: 0, linePoints: [
                .init(x: 170, y: 195), .init(x: 190, y: 195), .init(x: 190, y: 225), .init(x: 170, y: 225)
            ], score: 0.99),
        ],
        handedLines: nil
    )
    let parsed1 = ExamVolcMarkClient.parseCleanQuestionText(
        from: ocr1,
        answerResults: [],
        figurePixelRects: [numberLineFig]
    )
    #expect(parsed1.numberInt == 1)
    #expect(parsed1.stem == "画一画，算一算。")

    // 2. Reproduce fill-in arithmetic row: "(1) 9 - [ans] = [ans]    9 - [ans] = [ans]"
    let ocr2 = ExamVolcMarkClient.VolcOcrResult(
        pageText: nil,
        machineLines: [
            .init(lineText: "(1)", lineType: 0, linePoints: [
                .init(x: 40, y: 100), .init(x: 75, y: 100), .init(x: 75, y: 130), .init(x: 40, y: 130)
            ], score: 0.99),
            .init(lineText: "9-", lineType: 0, linePoints: [
                .init(x: 90, y: 100), .init(x: 120, y: 100), .init(x: 120, y: 130), .init(x: 90, y: 130)
            ], score: 0.99),
            .init(lineText: "=", lineType: 0, linePoints: [
                .init(x: 165, y: 100), .init(x: 185, y: 100), .init(x: 185, y: 130), .init(x: 165, y: 130)
            ], score: 0.99),
            .init(lineText: "9-", lineType: 0, linePoints: [
                .init(x: 340, y: 100), .init(x: 370, y: 100), .init(x: 370, y: 130), .init(x: 340, y: 130)
            ], score: 0.99),
            .init(lineText: "=", lineType: 0, linePoints: [
                .init(x: 415, y: 100), .init(x: 435, y: 100), .init(x: 435, y: 130), .init(x: 415, y: 130)
            ], score: 0.99),
        ],
        handedLines: nil
    )
    let ansJSON = """
    [
      {"id": 0, "answer_points": [{"x": 125, "y": 100}, {"x": 160, "y": 100}, {"x": 160, "y": 130}, {"x": 125, "y": 130}], "correct": true},
      {"id": 1, "answer_points": [{"x": 190, "y": 100}, {"x": 225, "y": 100}, {"x": 225, "y": 130}, {"x": 190, "y": 130}], "correct": true},
      {"id": 2, "answer_points": [{"x": 375, "y": 100}, {"x": 410, "y": 100}, {"x": 410, "y": 130}, {"x": 375, "y": 130}], "correct": true},
      {"id": 3, "answer_points": [{"x": 440, "y": 100}, {"x": 475, "y": 100}, {"x": 475, "y": 130}, {"x": 440, "y": 130}], "correct": true}
    ]
    """
    let answers = try JSONDecoder().decode([ExamVolcMarkClient.VolcAnswerResult].self, from: Data(ansJSON.utf8))
    let parsed2 = ExamVolcMarkClient.parseCleanQuestionText(from: ocr2, answerResults: answers, figurePixelRects: [])
    #expect(!parsed2.stem.contains("\n"))
    #expect(parsed2.stem.contains("9-____=____"))
    #expect(parsed2.stem.contains("    "))

    // 3. Structured solution strips ## headings and display math \[ ... \]
    let rawSol = """
    ## 解析
    在数轴上从7向左跳5格，最终到达的位置是2，计算可得：
    \\[
    7-5=2
    \\]
    ## 总结
    2
    """
    let structured = ExamVolcMarkClient.parseStructuredSolution(rawSol)
    #expect(structured.summary == "2")
    let body = try #require(structured.body)
    #expect(!body.contains("##"))
    #expect(!body.contains(#"\["#))
    #expect(!body.contains(#"\]"#))
    #expect(body.contains("7-5=2"))
}

@Test func volcCutOnlyModeWorksWithApiKeyAloneAndReconstructsBlanksFromHandedLines() throws {
    let suiteName = "cn.pang.xiaoya.exam-crop.cut-test.\(UUID().uuidString)"
    let isolated = try #require(UserDefaults(suiteName: suiteName))
    defer { isolated.removePersistentDomain(forName: suiteName) }

    // API Key alone (no Bot ID) unlocks ¥0.10/page EduQuestionCut, while mark credentials stay nil
    ExamVolcMarkClient.saveConfig(
        ExamVolcMarkConfig(enabled: true, apiKey: "cut-only-key", botId: "", defaultMode: .cutFirst),
        defaults: isolated
    )
    let cutCreds = try #require(ExamVolcMarkClient.cutCredentials(env: [:], defaults: isolated))
    #expect(cutCreds.apiKey == "cut-only-key")
    #expect(cutCreds.cutURL.absoluteString == ExamVolcMarkClient.defaultCutURLString)
    #expect(ExamVolcMarkClient.credentials(env: [:], defaults: isolated) == nil)

    let cutJSON = """
    {
      "ResponseMetadata": {
        "RequestId": "req-cut-1",
        "Action": "EduQuestionCut",
        "Version": "2026-01-01",
        "Service": "ask_echo",
        "Region": "China-North"
      },
      "Result": {
        "preprocessed_image_base64": "data:image/jpeg;base64,SGVsbG8=",
        "subject_type": 2,
        "department_type": 1,
        "orientation": 0,
        "dewarp_strength": 0.0,
        "cut_results": [
          {
            "cut_points": [
              {"x": 50, "y": 100}, {"x": 950, "y": 100},
              {"x": 950, "y": 400}, {"x": 50, "y": 400}
            ],
            "question_type": 5,
            "ocr_result": {
              "page_text": "1. 7-5=2",
              "machine_lines": [
                {"line_text": "1. 7-5=", "line_type": 0, "line_points": [
                  {"x": 60, "y": 120}, {"x": 180, "y": 120}, {"x": 180, "y": 150}, {"x": 60, "y": 150}
                ]}
              ],
              "handed_lines": [
                {"line_text": "2", "line_type": 1, "line_points": [
                  {"x": 190, "y": 120}, {"x": 230, "y": 120}, {"x": 230, "y": 150}, {"x": 190, "y": 150}
                ]}
              ]
            },
            "figure_detection_result": [
              {"class_name": 11, "figure_points": [{"x": 0, "y": 0}, {"x": 1000, "y": 1000}], "score": 0.99},
              {"class_name": 6, "figure_points": [{"x": 100, "y": 220}, {"x": 700, "y": 350}], "score": 0.95}
            ]
          }
        ]
      }
    }
    """
    let envelope = try JSONDecoder().decode(
        ExamVolcMarkClient.VolcAPIEnvelope<ExamVolcMarkClient.VolcCutResult>.self,
        from: Data(cutJSON.utf8)
    )
    let result = try #require(envelope.result)
    let decodedBytes = try #require(ExamVolcMarkClient.decodeDataURLImageBytes(result.preprocessedImageBase64 ?? ""))
    #expect(String(data: decodedBytes, encoding: .utf8) == "Hello")

    let converted = ExamVolcMarkClient.convertCutResultsToWorkbenchModels(
        cutResults: result.cutResults ?? [],
        imageSize: CGSize(width: 1_000, height: 1_000),
        subjectType: result.subjectType,
        departmentType: result.departmentType,
        durationMs: 1_100
    )
    #expect(converted.regions.count == 1)
    #expect(converted.document.modelName == "智能切题")
    #expect(converted.document.subjectName == "数学")
    #expect(converted.document.departmentName == "小学")
    #expect(converted.document.estimatedCostYuan == 0.10)
    let q = try #require(converted.document.questions.first)
    #expect(q.number == "1")
    #expect(q.stem == "7-5=____")
    #expect(q.figureBoxes.count == 1)
    #expect(q.gradingStatus == nil)
}

@Test func volcSingleQuestionMarkMapsAnswerBoxesBackToFullPageAndTracksCost() throws {
    let region = ExamRegion(number: 3, bounds: CGRect(x: 0.10, y: 0.40, width: 0.40, height: 0.30))
    let queryJSON = """
    {
      "task_id": "t_single_1",
      "status": "success",
      "usage": {"prompt_tokens": 3000, "completion_tokens": 300, "total_tokens": 3300},
      "mark_results": [
        {
          "mark_id": "sm1",
          "finish": true,
          "mark_points": [{"x": 0, "y": 0}, {"x": 400, "y": 0}, {"x": 400, "y": 300}, {"x": 0, "y": 300}],
          "answer_results": [
            {
              "id": 0,
              "answer_points": [{"x": 200, "y": 150}, {"x": 300, "y": 150}, {"x": 300, "y": 210}, {"x": 200, "y": 210}],
              "correct": false
            }
          ],
          "solution": "## 解析\\n计算可得 9-4=5。\\n## 总结\\n5"
        }
      ]
    }
    """
    let queryResult = try JSONDecoder().decode(ExamVolcMarkClient.VolcQueryResult.self, from: Data(queryJSON.utf8))
    let out = ExamVolcMarkClient.buildSingleQuestionOutput(
        from: queryResult,
        region: region,
        croppedSize: CGSize(width: 400, height: 300),
        fullPageSize: CGSize(width: 1_000, height: 1_000),
        durationMs: 2_600
    )
    #expect(out.gradingStatus == .wrong)
    #expect(out.answerSummary == "5")
    #expect(out.solution == "计算可得 9-4=5。")
    #expect(out.answerMarks.count == 1)
    let mapped = out.answerMarks[0].box
    // Local x=0.5..0.75 inside region x=0.10..0.50 -> full x=0.30..0.40
    #expect(abs(mapped.x1 - 0.30) < 0.001)
    #expect(abs(mapped.x2 - 0.40) < 0.001)
    // Local y=0.5..0.7 inside region y=0.40..0.70 -> full y=0.55..0.61
    #expect(abs(mapped.y1 - 0.55) < 0.001)
    #expect(abs(mapped.y2 - 0.61) < 0.001)
    // Cost: 3.0 * 0.015 + 0.3 * 0.043 = 0.045 + 0.0129 = 0.0579
    #expect(abs(out.estimatedCostYuan - 0.0579) < 0.0001)
}

@Test func questionBankAutoSavesAllQuestionsPreservesRawCropsUpsertsAndExportsA4() async throws {
    let bankDir = FileManager.default.temporaryDirectory
        .appending(path: "exam-bank-test-\(UUID())", directoryHint: .isDirectory)
    defer { try? FileManager.default.removeItem(at: bankDir) }
    let store = ExamQuestionBankStore(baseDirectory: bankDir)

    let ctx = try makeContext(width: 400, height: 400)
    ctx.setFillColor(red: 0.90, green: 0.89, blue: 0.86, alpha: 1)
    ctx.fill(CGRect(x: 0, y: 0, width: 400, height: 400))
    ctx.setFillColor(red: 0.15, green: 0.35, blue: 0.65, alpha: 1)
    ctx.fill(CGRect(x: 40, y: 220, width: 160, height: 120))
    let page = ExamCropPage(image: try #require(ctx.makeImage()), regions: [], elapsed: 0.1)

    let r1 = ExamRegion(number: 1, bounds: CGRect(x: 0.05, y: 0.05, width: 0.90, height: 0.40))
    let r2 = ExamRegion(number: 2, bounds: CGRect(x: 0.05, y: 0.50, width: 0.90, height: 0.40))

    // Pass 1: ¥0.10 pure cut auto-saves BOTH ungraded questions + raw handwritten crops + cleaned figure
    let cutDoc = ExamExtractedDocument(
        modelName: "火山切题", modelId: "EduQuestionCut", durationMs: 1_200, passages: [],
        questions: [
            ExamExtractedQuestion(
                id: "cut_q1", number: "1", type: "计算题", stem: "7-5=____",
                questionBox: ExamNormalizedBox(rect: r1.bounds),
                figureBoxes: [ExamNormalizedBox(x1: 0.10, y1: 0.10, x2: 0.50, y2: 0.40)],
                handwrittenText: "2",
                ocrRawJSON: "{\"page_text\":\"1. 7-5=2\"}"
            ),
            ExamExtractedQuestion(
                id: "cut_q2", number: "2", type: "填空题", stem: "9-4=____",
                questionBox: ExamNormalizedBox(rect: r2.bounds),
                handwrittenText: "6"
            ),
        ],
        subjectName: "数学", departmentName: "小学", estimatedCostYuan: 0.10
    )

    let save1 = try await store.saveScannedSheet(
        sheetId: "sheet-1", title: "第一单元练习", page: page, regions: [r1, r2], document: cutDoc
    )
    #expect(save1.savedCount == 2)
    let stats1 = try await store.loadStats()
    #expect(stats1.totalQuestions == 2)
    #expect(stats1.ungradedCount == 2)
    #expect(stats1.subjects == ["数学"])

    let initialQuestions = try await store.queryQuestions()
    let bankQ1Id = try #require(save1.questionIdBySourceId["cut_q1"])
    let bankQ2Id = try #require(save1.questionIdBySourceId["cut_q2"])
    let savedQ1 = try #require(initialQuestions.first(where: { $0.id == bankQ1Id }))
    let rawCropPath = try #require(savedQ1.rawCropAssetPath)
    #expect(FileManager.default.fileExists(atPath: store.assetURL(for: rawCropPath).path))
    let figPath = try #require(savedQ1.figures.first?.cleanAssetPath)
    #expect(FileManager.default.fileExists(atPath: store.assetURL(for: figPath).path))
    #expect(savedQ1.ocrRawJSON == "{\"page_text\":\"1. 7-5=2\"}")
    #expect(savedQ1.attempts.count == 1)

    // User manually edits Q1 stem -> must be preserved across subsequent re-grade upsert
    try await store.updateQuestionEdits(
        questionId: bankQ1Id, displayNumber: "1", questionType: "计算题",
        stem: "算一算：7 - 5 = ____", options: [],
        answerSummary: nil, solution: nil, mistakeReason: nil, tags: ["20以内减法"]
    )

    // Pass 2: Full-page grading on SAME sheetId upserts in place (no duplicate rows!)
    let markDoc = ExamExtractedDocument(
        modelName: "火山作业批改", modelId: "HomeWorkMark", durationMs: 4_500, passages: [],
        questions: [
            ExamExtractedQuestion(
                id: "mark_q1", number: "1", type: "计算题", stem: "7-5=____",
                questionBox: ExamNormalizedBox(rect: r1.bounds),
                gradingStatus: .correct, answerSummary: "2", solution: "7减5等于2。"
            ),
            ExamExtractedQuestion(
                id: "mark_q2", number: "2", type: "填空题", stem: "9-4=____",
                questionBox: ExamNormalizedBox(rect: r2.bounds),
                gradingStatus: .wrong, answerSummary: "5", solution: "9减4等于5。"
            ),
        ],
        subjectName: "数学", departmentName: "小学", estimatedCostYuan: 0.12
    )
    let save2 = try await store.saveScannedSheet(
        sheetId: "sheet-1", title: "第一单元练习", page: page, regions: [r1, r2], document: markDoc
    )
    #expect(save2.savedCount == 2)
    let stats2 = try await store.loadStats()
    #expect(stats2.totalQuestions == 2)
    #expect(stats2.wrongActiveCount == 1)
    #expect(stats2.correctCount == 1)

    let afterMark = try await store.queryQuestions()
    let updatedQ1 = try #require(afterMark.first(where: { $0.id == bankQ1Id }))
    #expect(updatedQ1.stem == "算一算：7 - 5 = ____") // Manual edit preserved!
    #expect(updatedQ1.latestGradingStatus == .correct)
    #expect(updatedQ1.answerSummary == "2")

    let updatedQ2 = try #require(afterMark.first(where: { $0.id == bankQ2Id }))
    #expect(updatedQ2.latestGradingStatus == .wrong)
    #expect(updatedQ2.masteryStatus == .wrongActive)
    #expect(updatedQ2.wrongCount == 1)

    // Pass 3: Record redo mastery on Q2 -> preserves Attempt #1 (wrong + original handwritten crop) & adds Attempt #2 (mastered)
    try await store.recordRedoAttempt(questionId: bankQ2Id, isCorrect: true, mistakeReason: "计算粗心")
    let masteredList = try await store.queryQuestions(filter: ExamBankFilter(gradingFilter: .mastered))
    #expect(masteredList.count == 1)
    #expect(masteredList[0].attempts.count == 2)
    #expect(masteredList[0].attempts[0].gradingStatus == "wrong")
    #expect(masteredList[0].attempts[0].sourceCropAssetPath != nil)
    #expect(masteredList[0].attempts[1].gradingStatus == "correct")

    // Pass 4: Build cross-sheet A4 export directly from Question Bank
    let exportInputs = try await store.buildExportInputs(for: afterMark)
    let pdfData = try ExamWorksheetRenderer.renderPDFData(sheets: exportInputs)
    #expect(String(data: pdfData.prefix(5), encoding: .ascii) == "%PDF-")
}

@Test func volcClipsDownstreamOverlapBleedOverSanitizesLatexAndSortsTwoColumns() throws {
    // Reproduces real-world double-column elementary math paper where:
    // - Q2's cut_points extend down into Q3 (because of tall vertical-division handwriting),
    //   bleeding Q3's header and raw LaTeX (\underline, \begin{array}, \enclose{longdiv}) into Q2.
    // - Q3 has tall handwritten vertical divisions and a stray score mark near "(9 分)".
    // - Right-column Q5 appears out-of-order between left-column questions in Volcengine's array.
    let cutJSON = """
    {
      "Result": {
        "subject_type": 2,
        "department_type": 1,
        "cut_results": [
          {
            "cut_points": [{"x": 110, "y": 310}, {"x": 515, "y": 310}, {"x": 515, "y": 483}, {"x": 110, "y": 483}],
            "question_type": 7,
            "ocr_result": {
              "machine_lines": [
                {"line_text": "2.用竖式计算,带★的要验算。(共 13 分)", "line_points": [{"x": 156, "y": 308}, {"x": 380, "y": 308}, {"x": 380, "y": 324}, {"x": 156, "y": 324}]},
                {"line_text": "$76÷4=$", "line_points": [{"x": 170, "y": 330}, {"x": 213, "y": 330}, {"x": 213, "y": 342}, {"x": 170, "y": 342}]},
                {"line_text": "$243÷8=$", "line_points": [{"x": 289, "y": 331}, {"x": 339, "y": 331}, {"x": 339, "y": 343}, {"x": 289, "y": 343}]},
                {"line_text": "$822÷6=$", "line_points": [{"x": 413, "y": 333}, {"x": 462, "y": 333}, {"x": 462, "y": 345}, {"x": 413, "y": 345}]},
                {"line_text": "3.先在方框里选出下面竖式计算错误的原因、再改正。（9 分）", "line_points": [{"x": 151, "y": 427}, {"x": 481, "y": 427}, {"x": 481, "y": 445}, {"x": 151, "y": 445}]},
                {"line_text": "$\\\\underline {14}$改正.", "line_points": [{"x": 166, "y": 451}, {"x": 246, "y": 451}, {"x": 246, "y": 470}, {"x": 166, "y": 470}]},
                {"line_text": "$\\\\begin{array}{r} 101\\\\\\\\ -\\\\enclose{longdiv} {505}\\\\end{array} $改正:", "line_points": [{"x": 491, "y": 453}, {"x": 569, "y": 453}, {"x": 569, "y": 473}, {"x": 491, "y": 473}]}
              ],
              "handed_lines": [
                {"line_text": "19", "line_points": [{"x": 218, "y": 326}, {"x": 238, "y": 326}, {"x": 238, "y": 346}, {"x": 218, "y": 346}]},
                {"line_text": "30……3", "line_points": [{"x": 340, "y": 327}, {"x": 408, "y": 327}, {"x": 408, "y": 348}, {"x": 340, "y": 348}]},
                {"line_text": "137", "line_points": [{"x": 463, "y": 326}, {"x": 491, "y": 326}, {"x": 491, "y": 347}, {"x": 463, "y": 347}]}
              ]
            }
          },
          {
            "cut_points": [{"x": 550, "y": 130}, {"x": 910, "y": 130}, {"x": 910, "y": 250}, {"x": 550, "y": 250}],
            "question_type": 2,
            "ocr_result": {
              "machine_lines": [
                {"line_text": "5.小猫可以怎么走?(", "line_points": [{"x": 560, "y": 140}, {"x": 760, "y": 140}, {"x": 760, "y": 156}, {"x": 560, "y": 156}]}
              ],
              "handed_lines": [
                {"line_text": "A", "line_points": [{"x": 765, "y": 140}, {"x": 782, "y": 140}, {"x": 782, "y": 156}, {"x": 765, "y": 156}]}
              ]
            }
          },
          {
            "cut_points": [{"x": 109, "y": 428}, {"x": 479, "y": 428}, {"x": 479, "y": 612}, {"x": 109, "y": 612}],
            "question_type": 4,
            "ocr_result": {
              "machine_lines": [
                {"line_text": "3. 先在方框里选出下面竖式计算错误的原因,再改正。(9 分)", "line_points": [{"x": 151, "y": 429}, {"x": 479, "y": 429}, {"x": 479, "y": 446}, {"x": 151, "y": 446}]},
                {"line_text": "①除到被除数的十位时,不够商1而商0后,没有将十位与个位的数合起来继续除,", "line_points": [{"x": 163, "y": 545}, {"x": 470, "y": 545}, {"x": 470, "y": 561}, {"x": 163, "y": 561}]}
              ],
              "handed_lines": [
                {"line_text": "8", "line_points": [{"x": 592, "y": 424}, {"x": 631, "y": 424}, {"x": 631, "y": 446}, {"x": 592, "y": 446}]},
                {"line_text": "vertical", "line_points": [{"x": 254, "y": 448}, {"x": 312, "y": 448}, {"x": 312, "y": 538}, {"x": 254, "y": 538}]}
              ]
            }
          },
          {
            "cut_points": [{"x": 550, "y": 260}, {"x": 910, "y": 260}, {"x": 910, "y": 380}, {"x": 550, "y": 380}],
            "question_type": 2,
            "ocr_result": {
              "machine_lines": [
                {"line_text": "6.共装满几箱？", "line_points": [{"x": 560, "y": 270}, {"x": 700, "y": 270}, {"x": 700, "y": 286}, {"x": 560, "y": 286}]}
              ]
            }
          }
        ]
      }
    }
    """
    let envelope = try JSONDecoder().decode(
        ExamVolcMarkClient.VolcAPIEnvelope<ExamVolcMarkClient.VolcCutResult>.self,
        from: Data(cutJSON.utf8)
    )
    let result = try #require(envelope.result)
    let converted = ExamVolcMarkClient.convertCutResultsToWorkbenchModels(
        cutResults: result.cutResults ?? [],
        imageSize: CGSize(width: 1_000, height: 1_000),
        subjectType: result.subjectType,
        departmentType: result.departmentType,
        durationMs: 900
    )

    // Two-column natural reading order: left column (2, 3) before right column (5, 6)
    #expect(converted.document.questions.map(\.number) == ["2", "3", "5", "6"])

    // Q2 must clip Q3's bleed-over completely and keep spaced blanks between equations
    let q2 = converted.document.questions[0]
    #expect(!q2.stem.contains("先在方框里选出"))
    #expect(!q2.stem.contains("underline"))
    #expect(!q2.stem.contains("enclose"))
    #expect(q2.stem.contains("76÷4=____"))
    #expect(q2.stem.contains("243÷8=____  822÷6=____") || q2.stem.contains("243÷8=____    822÷6=____"))

    // Q3 must NOT attach bogus ____ after "(9 分)" or "继续除,"
    let q3 = converted.document.questions[1]
    #expect(!q3.stem.contains("____"))

    // Q5 auto-closes dangling unclosed "(____" -> "(____)"
    let q5 = converted.document.questions[2]
    #expect(q5.stem == "小猫可以怎么走?(____)")

    // LaTeX sanitizer strips raw array/underline/enclose markup if encountered in solutions or standalone OCR
    let sanitized = ExamVolcMarkClient.prettifyMathText(#"$\underline{14}$ $\begin{array}{r} 101\\ 7\enclose{longdiv}{727}\\ \hline 0\end{array}$"#)
    #expect(!sanitized.contains(#"\underline"#))
    #expect(!sanitized.contains(#"\begin"#))
    #expect(!sanitized.contains(#"\enclose"#))
    #expect(!sanitized.contains(#"\hline"#))
    #expect(sanitized.contains("14"))
    #expect(sanitized.contains("727"))
}

@Test func volcPreservesCompositeReadingSubQuestionsCleansExtendedLatexAndProtectsProseStart() throws {
    // 1. Composite reading comprehension block with numbered sub-questions + choice options
    let readingOCR = ExamVolcMarkClient.VolcOcrResult(
        pageText: nil,
        machineLines: [
            .init(lineText: "大兴安岭是我国最长的山脉之一。", lineType: 0, linePoints: [.init(x: 40, y: 100), .init(x: 500, y: 100), .init(x: 500, y: 120), .init(x: 40, y: 120)], score: 0.99),
            .init(lineText: "22万平方公里，年产木材300多万立方米。", lineType: 0, linePoints: [.init(x: 40, y: 130), .init(x: 500, y: 130), .init(x: 500, y: 150), .init(x: 40, y: 150)], score: 0.99),
            .init(lineText: "1. 从文中用“____”画出两个具体数据。", lineType: 0, linePoints: [.init(x: 40, y: 180), .init(x: 500, y: 180), .init(x: 500, y: 200), .init(x: 40, y: 200)], score: 0.99),
            .init(lineText: "2. 树种“比较单纯”的原因是（ ）。", lineType: 0, linePoints: [.init(x: 40, y: 210), .init(x: 500, y: 210), .init(x: 500, y: 230), .init(x: 40, y: 230)], score: 0.99),
            .init(lineText: "A. 夏季多雨", lineType: 0, linePoints: [.init(x: 40, y: 240), .init(x: 200, y: 240), .init(x: 200, y: 260), .init(x: 40, y: 260)], score: 0.99),
            .init(lineText: "B. 气候较寒冷", lineType: 0, linePoints: [.init(x: 40, y: 270), .init(x: 200, y: 270), .init(x: 200, y: 290), .init(x: 40, y: 290)], score: 0.99),
            .init(lineText: "3. 文中提到落叶松有哪些用途？", lineType: 0, linePoints: [.init(x: 40, y: 300), .init(x: 500, y: 300), .init(x: 500, y: 320), .init(x: 40, y: 320)], score: 0.99),
        ],
        handedLines: nil
    )
    // Simulated underline answer_result at the very start of prose line "22万平方公里..."
    let ansJSON = #"{"id":0,"answer_points":[{"x":20,"y":132},{"x":36,"y":132},{"x":36,"y":148},{"x":20,"y":148}],"correct":true}"#
    let underlineAns = try JSONDecoder().decode(ExamVolcMarkClient.VolcAnswerResult.self, from: Data(ansJSON.utf8))
    let parsed = ExamVolcMarkClient.parseCleanQuestionText(from: readingOCR, answerResults: [underlineAns])
    #expect(parsed.options.isEmpty)
    #expect(!parsed.stem.contains("____  22万"))
    #expect(!parsed.stem.contains("____22万"))
    #expect(parsed.stem.contains("B. 气候较寒冷\n3. 文中提到落叶松有哪些用途？"))

    // 2. Extended LaTeX cleanup in structured solution (\phantom, \underline, \square, \geqslant, ^\circ, stray $, ``` fences)
    let rawSolution = """
    ## 解析
    ```
    19
    4 )76
    \\underline{4\\phantom{6}}
    36
    ```
    要使\\square24÷8的商是三位数，需满足\\square\\geqslant8；旋转半圈即旋转180^\\circ。
    $ 104 3)312
    ## 总结
    商为103余6$。\\square里最小填8。
    """
    let structured = ExamVolcMarkClient.parseStructuredSolution(rawSolution)
    let body = try #require(structured.body)
    let summary = try #require(structured.summary)
    #expect(!body.contains("```"))
    #expect(!body.contains(#"\phantom"#))
    #expect(!body.contains(#"\underline"#))
    #expect(!body.contains("slant"))
    #expect(!body.contains("^°"))
    #expect(!body.contains("$"))
    #expect(body.contains("□24÷8"))
    #expect(body.contains("□≥8"))
    #expect(body.contains("180°"))
    #expect(!summary.contains("$"))
    #expect(summary.contains("商为103余6。□里最小填8。"))
}

@Test func structuredQuestionL2HandlesMathVerticalCalcReadingCompositeMultiSubjectAndSQLitePersistence() async throws {
    // 1. Math vertical calculation + ASCII vertical math solution cards + Unicode sub/superscripts
    let verticalQ = ExamExtractedQuestion(
        id: "m_q2", number: "2", type: "竖式计算题",
        stem: "用竖式计算,带★的要验算。(共 13 分)\n76÷4=____    243÷8=____    ★823÷4=____",
        answerSummary: "76÷4=19；243÷8=30……3；823÷4=205……3",
        solution: """
        19
        4)76
          4
        ---
          36
          36
        ---
           0
           30
        8)243
          24
        ---
            3
        验算：
          205
        ×   4
        -----
          820
        +   3
        -----
          823
        """
    )
    let structuredMath = ExamQuestionStructurer.structure(question: verticalQ)
    #expect(structuredMath.questionKind == .verticalCalc)
    #expect(structuredMath.calcItems.count == 3)
    #expect(structuredMath.calcItems[2].starred == true)
    #expect(structuredMath.calcItems[0].style == .verticalArea)
    let mathBlocks = structuredMath.solution?.blocks ?? []
    let verticalCards = mathBlocks.filter { $0.type == .verticalMath }
    #expect(verticalCards.count == 3)
    #expect(verticalCards[0].title == "76 ÷ 4")
    #expect(verticalCards[1].title == "243 ÷ 8")
    #expect(verticalCards[2].title == "验算")

    // 2. Math comparison question with ○ + side-right figure + multi-figure inlineRow
    let compareQ = ExamExtractedQuestion(
        id: "m_q5", number: "2", type: "填空题",
        stem: "在○里填“>”“<”或“=”。\n480÷8____  480÷6    660÷6____  606÷6    420÷6 360÷6",
        figureBoxes: [
            ExamNormalizedBox(x1: 0.1, y1: 0.5, x2: 0.25, y2: 0.7),
            ExamNormalizedBox(x1: 0.3, y1: 0.5, x2: 0.45, y2: 0.7),
            ExamNormalizedBox(x1: 0.5, y1: 0.5, x2: 0.65, y2: 0.7),
        ]
    )
    let structuredCompare = ExamQuestionStructurer.structure(question: compareQ)
    #expect(structuredCompare.calcItems.count == 3)
    #expect(structuredCompare.calcItems[0].expression == "480÷8 ○ 480÷6")
    #expect(structuredCompare.calcItems[2].expression == "420÷6 ○ 360÷6")
    #expect(structuredCompare.figureLayout == .inlineRow)
    #expect(structuredCompare.figureColumns == 3)

    // 3. Chinese composite classical reading with section title + passage + annotations + sub-questions + mapped answers
    let classicalQ = ExamExtractedQuestion(
        id: "c_q3", number: "3", type: "选择题",
        stem: """
        五、小古文阅读    猫捕鱼
        缸中有金鱼，一猫伏缸上，欲捕鱼，失足坠水中，急跃起，全身皆湿。
        注释：
        缸：盛水的大口器物，这里指鱼缸。 伏：趴在东西上面。
        1. 用“/”给下面的句子断句（画两处）。
        2. 猫“失足坠水中”的原因是（____）。
        A. 水太满 B. 没站稳 C. 鱼拉进去 D. 睡着了
        """,
        answerSummary: "1. 一猫/伏缸上/欲捕鱼 2. B",
        solution: "按照语义断两处为一猫/伏缸上/欲捕鱼。\n文中说明猫趴在缸上没站稳，选B。"
    )
    let structuredChinese = ExamQuestionStructurer.structure(question: classicalQ)
    #expect(structuredChinese.questionKind == .readingComposite)
    #expect(structuredChinese.sectionLabel == "五、小古文阅读")
    #expect(structuredChinese.materials.count == 2)
    #expect(structuredChinese.materials[0].kind == .prose)
    #expect(structuredChinese.materials[0].title == "猫捕鱼")
    #expect(structuredChinese.materials[1].kind == .annotations)
    #expect(structuredChinese.materials[1].items.count == 2)
    #expect(structuredChinese.subQuestions.count == 2)
    #expect(structuredChinese.subQuestions[0].answer == "一猫/伏缸上/欲捕鱼")
    #expect(structuredChinese.subQuestions[1].options.count == 4)
    #expect(structuredChinese.subQuestions[1].answer == "B")
    #expect(structuredChinese.solution?.blocks.count == 2)
    #expect(structuredChinese.solution?.blocks[1].type == .subAnswer)

    // 4. Chemical/Physics Unicode sub/superscripts + English cloze/wordBank Schema round-trip
    let chem = ExamVolcMarkClient.prettifyMathText(#"CO_2 与 H_{2}O 反应，加速度 9.8 m/s^2，10^{3} Pa"#)
    #expect(chem == "CO₂ 与 H₂O 反应，加速度 9.8 m/s²，10³ Pa")

    let cloze = ExamStructuredQuestion(
        displayNumber: "1",
        questionKind: .cloze,
        materials: [
            ExamStructuredMaterial(kind: .wordBank, title: "Word Bank", items: ["suddenly", "quietly"]),
            ExamStructuredMaterial(kind: .prose, paragraphs: ["It was raining. I went into a cafe and (1)____ met a friend."]),
        ],
        subQuestions: [
            ExamStructuredSubQuestion(label: "(1)", kind: "singleChoice", prompt: "", options: ["A. suddenly", "B. quietly"], answer: "A"),
        ]
    )
    let roundTripped = ExamStructuredQuestion.decodeJSONString(cloze.encodeJSONString())
    #expect(roundTripped == cloze)

    // 5. SQLite Question Bank persists & reloads `structured_json` cleanly
    let bankDir = FileManager.default.temporaryDirectory
        .appending(path: "exam-structured-bank-\(UUID())", directoryHint: .isDirectory)
    defer { try? FileManager.default.removeItem(at: bankDir) }
    let store = ExamQuestionBankStore(baseDirectory: bankDir)

    let ctx = try makeContext(width: 200, height: 200)
    ctx.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
    ctx.fill(CGRect(x: 0, y: 0, width: 200, height: 200))
    let page = ExamCropPage(image: try #require(ctx.makeImage()), regions: [], elapsed: 0.05)
    let r = ExamRegion(number: 2, bounds: CGRect(x: 0.05, y: 0.05, width: 0.9, height: 0.4))
    let doc = ExamExtractedDocument(modelName: "火山作业批改", modelId: "HomeWorkMark", durationMs: 500, passages: [], questions: [verticalQ], subjectName: "数学")
    _ = try await store.saveScannedSheet(sheetId: "s-struct", title: "结构化测试卷", page: page, regions: [r], document: doc)

    let loaded = try await store.queryQuestions()
    #expect(loaded.count == 1)
    let loadedStruct = try #require(loaded[0].structured)
    #expect(loadedStruct.questionKind == .verticalCalc)
    #expect(loadedStruct.calcItems.count == 3)
    #expect(loadedStruct.solution?.blocks.filter { $0.type == .verticalMath }.count == 3)
}

@Test func multiFeatureFingerprintingDeduplicatesReuploadsReshootsAndPreventsMathOrDiagramCollisions() async throws {
    // 1. Unit check: OCR punctuation/blank/typo jitter matches, while same-template different-number math NEVER collides
    let fpCompareA1 = ExamQuestionFingerprint(
        stem: "在○里填“>”“<”或“=”。\n480÷8____480÷6  660÷6____606÷6  420÷6 360÷6"
    )
    let fpCompareA2 = ExamQuestionFingerprint(
        stem: "2. 在○里填“>””<”或“=”。\n480÷8____  480÷6    660÷6____  606÷6    420÷6____  360÷6"
    )
    let fpCompareB = ExamQuestionFingerprint(
        stem: "在○里填“>”“<”或“=”。\n345÷5____  354÷5    360÷2÷3____  360÷3÷2  190÷6 190÷4"
    )
    #expect(ExamQuestionFingerprint.match(fpCompareA1, fpCompareA2).isMatch == true)
    #expect(ExamQuestionFingerprint.match(fpCompareA1, fpCompareB).isMatch == false)

    // 2. Unit check: Short-stem diagram questions separated by perceptual dHash, matched under brightness shift
    func makeDiagram(verticalBars: Bool, brightness: CGFloat = 1.0) throws -> CGImage {
        let ctx = try makeContext(width: 120, height: 120)
        ctx.setFillColor(red: 0.96 * brightness, green: 0.96 * brightness, blue: 0.96 * brightness, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: 120, height: 120))
        ctx.setFillColor(red: 0.1 * brightness, green: 0.1 * brightness, blue: 0.1 * brightness, alpha: 1)
        if verticalBars {
            ctx.fill(CGRect(x: 15, y: 10, width: 22, height: 100))
            ctx.fill(CGRect(x: 75, y: 10, width: 28, height: 100))
        } else {
            ctx.fill(CGRect(x: 10, y: 15, width: 100, height: 22))
            ctx.fill(CGRect(x: 10, y: 75, width: 100, height: 28))
        }
        return try #require(ctx.makeImage())
    }
    let diag1Light = try makeDiagram(verticalBars: true, brightness: 1.0)
    let diag1Dim = try makeDiagram(verticalBars: true, brightness: 0.82)
    let diag2 = try makeDiagram(verticalBars: false, brightness: 1.0)
    let fpDiag1a = ExamQuestionFingerprint(stem: "看图列式计算。", figureImages: [diag1Light])
    let fpDiag1b = ExamQuestionFingerprint(stem: "看图列式计算", figureImages: [diag1Dim])
    let fpDiag2 = ExamQuestionFingerprint(stem: "看图列式计算。", figureImages: [diag2])
    #expect(ExamQuestionFingerprint.match(fpDiag1a, fpDiag1b).isMatch == true)
    #expect(ExamQuestionFingerprint.match(fpDiag1a, fpDiag2).isMatch == false)

    // 3. End-to-end SQLite store dedup:
    //    Pass A: Initial scan
    //    Pass B: Exact same source photo re-uploaded with brand-new sheetId -> 0 duplicates, 0 extra attempts
    //    Pass C: Camera re-shoot (different source photo SHA + slight OCR typo) -> 0 duplicates, detects reshoot, appends Attempt #2!
    let bankDir = FileManager.default.temporaryDirectory
        .appending(path: "exam-dedup-test-\(UUID())", directoryHint: .isDirectory)
    defer { try? FileManager.default.removeItem(at: bankDir) }
    let store = ExamQuestionBankStore(baseDirectory: bankDir)

    let page1 = ExamCropPage(image: diag1Light, regions: [], elapsed: 0.1, sourceImageSha256: "source_sha_orig_001")
    let page1DewarpedAgain = ExamCropPage(image: diag1Dim, regions: [], elapsed: 0.1, sourceImageSha256: "source_sha_orig_001")
    let pageReshoot = ExamCropPage(image: diag1Dim, regions: [], elapsed: 0.1, sourceImageSha256: "source_sha_camera_reshoot_002")

    let r1 = ExamRegion(number: 1, bounds: CGRect(x: 0.05, y: 0.05, width: 0.90, height: 0.40))
    let r2 = ExamRegion(number: 2, bounds: CGRect(x: 0.05, y: 0.50, width: 0.90, height: 0.40))

    let docA = ExamExtractedDocument(
        modelName: "火山切题", modelId: "EduQuestionCut", durationMs: 900, passages: [],
        questions: [
            ExamExtractedQuestion(id: "a1", number: "1", type: "填空题", stem: "商场需要运输 303 个花瓶,每 8 个装一箱,一共装满了多少箱? 还剩多少个?", questionBox: ExamNormalizedBox(rect: r1.bounds)),
            ExamExtractedQuestion(id: "a2", number: "2", type: "口算题", stem: "直接写出得数。(共8分)\n800÷4=____ 280÷7=____ 84÷4=____", questionBox: ExamNormalizedBox(rect: r2.bounds)),
        ],
        subjectName: "数学", departmentName: "小学", estimatedCostYuan: 0.10
    )

    let resA = try await store.saveScannedSheet(sheetId: "sheet-uuid-1", title: "数学卷", page: page1, regions: [r1, r2], document: docA)
    #expect(resA.insertedCount == 2)
    #expect(resA.mergedCount == 0)

    // Pass B: Same original file dropped again with brand-new sheetId + upgraded with grading/solution
    let docB = ExamExtractedDocument(
        modelName: "火山作业批改", modelId: "HomeWorkMark", durationMs: 3000, passages: [],
        questions: [
            ExamExtractedQuestion(id: "b1", number: "1", type: "填空题", stem: "商场需要运输303个花瓶，每8个装一箱，一共装满了多少箱？还剩多少个？", questionBox: ExamNormalizedBox(rect: r1.bounds), gradingStatus: .wrong, answerSummary: "37箱剩7个", solution: "303÷8=37……7"),
            ExamExtractedQuestion(id: "b2", number: "2", type: "口算题", stem: "直接写出得数。\n800÷4=____  280÷7=____  84÷4=____", questionBox: ExamNormalizedBox(rect: r2.bounds), gradingStatus: .correct, answerSummary: "200 40 21"),
        ],
        subjectName: "数学", departmentName: "小学", estimatedCostYuan: 0.15
    )
    let resB = try await store.saveScannedSheet(sheetId: "sheet-uuid-2-new", title: "数学卷", page: page1DewarpedAgain, regions: [r1, r2], document: docB)
    #expect(resB.isReusedSheet == true)
    #expect(resB.insertedCount == 0)
    #expect(resB.mergedCount == 2)
    let afterB = try await store.queryQuestions()
    #expect(afterB.count == 2)
    #expect(afterB.allSatisfy { $0.attempts.count == 1 }) // Same source photo did NOT inflate attempts!

    // Pass C: Camera re-shoot with different photo SHA + slight OCR typo ("商扬" instead of "商场"), now child got Q1 RIGHT!
    let docC = ExamExtractedDocument(
        modelName: "火山作业批改", modelId: "HomeWorkMark", durationMs: 3000, passages: [],
        questions: [
            ExamExtractedQuestion(id: "c1", number: "1", type: "填空题", stem: "商扬需要运输 303 个花瓶，每 8 个装一箱，一共装满了多少箱？还剩多少个？", questionBox: ExamNormalizedBox(rect: r1.bounds), gradingStatus: .correct),
            ExamExtractedQuestion(id: "c2", number: "2", type: "口算题", stem: "直接写出得数。(共8分)\n800÷4=____ 280÷7=____ 84÷4=____", questionBox: ExamNormalizedBox(rect: r2.bounds), gradingStatus: .correct),
        ],
        subjectName: "数学", departmentName: "小学", estimatedCostYuan: 0.15
    )
    let resC = try await store.saveScannedSheet(sheetId: "sheet-uuid-3-reshoot", title: "手机重拍", page: pageReshoot, regions: [r1, r2], document: docC)
    #expect(resC.isReshootSheet == true)
    #expect(resC.insertedCount == 0)
    #expect(resC.mergedCount == 2)
    let afterC = try await store.queryQuestions()
    #expect(afterC.count == 2) // STILL only 2 unique questions!
    let q1AfterReshoot = try #require(afterC.first(where: { $0.stem.contains("303") }))
    #expect(q1AfterReshoot.attempts.count == 2) // Appended Attempt #2 from new camera photo!
    #expect(q1AfterReshoot.masteryStatus == .mastered) // Previously wrongActive -> now correct -> mastered!
}

@Test func structuredWorksheetRendererHandlesVerticalCalcComparisonCirclesMultiFiguresAndReadingSubQuestions() throws {
    let cs = CGColorSpaceCreateDeviceRGB()
    let ctx = try #require(CGContext(
        data: nil, width: 400, height: 240, bitsPerComponent: 8, bytesPerRow: 0,
        space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ))
    ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
    ctx.fill(CGRect(x: 0, y: 0, width: 400, height: 240))
    ctx.setStrokeColor(CGColor(red: 0.12, green: 0.12, blue: 0.12, alpha: 1))
    ctx.setLineWidth(4)
    ctx.stroke(CGRect(x: 30, y: 30, width: 120, height: 120))
    ctx.setStrokeColor(CGColor(red: 0.92, green: 0.14, blue: 0.14, alpha: 1)) // red ink should be cleaned by default
    ctx.move(to: CGPoint(x: 10, y: 10))
    ctx.addLine(to: CGPoint(x: 160, y: 160))
    ctx.strokePath()
    let page = ExamCropPage(image: try #require(ctx.makeImage()), regions: [], elapsed: 0.01)

    let fiveSymmetryBoxes = (0..<5).map { i in
        ExamNormalizedBox(x1: Double(i) * 0.18 + 0.02, y1: 0.1, x2: Double(i) * 0.18 + 0.16, y2: 0.6)
    }

    let qVertical = ExamExtractedQuestion(
        id: "q_vert",
        number: "1",
        type: "计算题",
        stem: "用竖式计算，带★的要验算。(14分)\n★486÷3= 508÷4= ★725÷6= 618÷3="
    )
    let qCompare = ExamExtractedQuestion(
        id: "q_cmp",
        number: "2",
        type: "填空题",
        stem: "在○里填上“>”“<”或“=”。\n240÷4○240÷6  320÷8○40  180÷3○180÷2"
    )
    let qFiveFigs = ExamExtractedQuestion(
        id: "q_figs",
        number: "3",
        type: "填空题",
        stem: "下面的图形中，是轴对称图形的有（    ）个。",
        figureBoxes: fiveSymmetryBoxes
    )
    let qReading = ExamExtractedQuestion(
        id: "q_read",
        number: "4",
        type: "阅读理解",
        stem: """
        五、小古文阅读    猫捕鱼
        缸中有金鱼，一猫伏缸上，欲捕食之。失足坠水中，急跃起，全身皆湿。
        注释：①伏：趴在。②欲：想要。
        1. 解释加点字“欲”的意思。
        A. 想要    B. 喜欢    C. 准备
        2. 用自己的话说说小猫掉进水里后的表现。
        """
    )
    let qWordBankTable = ExamExtractedQuestion(
        id: "q_en",
        number: "5",
        type: "综合练习",
        stem: "Choose the right word.",
        structured: ExamStructuredQuestion(
            sectionLabel: "选词填空",
            questionKind: .cloze,
            materials: [
                ExamStructuredMaterial(kind: .wordBank, title: "Word Bank", items: ["apple", "banana", "orange"]),
                ExamStructuredMaterial(kind: .table, title: "Price List", tableRows: [["Item", "Price"], ["Apple", "$2"], ["Banana", "$1"]]),
            ],
            subQuestions: [
                ExamStructuredSubQuestion(label: "(1)", kind: "fillBlank", prompt: "I like eating an ____."),
                ExamStructuredSubQuestion(label: "(2)", kind: "shortAnswer", prompt: "Why do you like fruit?"),
            ]
        )
    )

    let doc = ExamExtractedDocument(
        modelName: "test", modelId: "m", durationMs: 50, passages: [],
        questions: [qVertical, qCompare, qFiveFigs, qReading, qWordBankTable]
    )
    let input = ExamDocumentExporter.ExportSheetInput(title: "结构化验收", page: page, document: doc)
    let options = ExamWorksheetOptions(title: "结构化 A4 出版级验收卷", density: .standard)
    #expect(options.figureOptions.removeRedInk == true)

    let pdfData = try ExamWorksheetRenderer.renderPDFData(sheets: [input], options: options)
    let pdfDoc = try #require(PDFDocument(data: pdfData))
    #expect(pdfDoc.pageCount >= 1 && pdfDoc.pageCount <= 3)

    let text = (0..<pdfDoc.pageCount).compactMap { pdfDoc.page(at: $0)?.string }.joined(separator: "\n")
    #expect(text.contains("★486÷3"))
    #expect(text.contains("240÷4"))
    #expect(text.contains("猫捕鱼"))
    #expect(text.contains("缸中有金鱼"))
    #expect(text.contains("注释"))
    #expect(text.contains("Word Bank"))
    #expect(text.contains("Price List"))
    #expect(text.contains("共 \(pdfDoc.pageCount) 页"))
}
