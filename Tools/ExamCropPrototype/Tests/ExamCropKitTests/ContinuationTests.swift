import CoreGraphics
import CoreText
import Foundation
import ImageIO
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
