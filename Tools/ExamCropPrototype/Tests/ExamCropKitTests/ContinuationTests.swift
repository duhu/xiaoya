import CoreGraphics
import CoreText
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import ExamCropKit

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
