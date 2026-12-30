import AppKit
import PDFKit
import SwiftUI
import UniformTypeIdentifiers
import XiaoyaCore

/// Native CoreGraphics + PDFKit A4 renderer for 小芽数学 targeted paper calculation drills.
/// Prints batch code, dynamic pitfall reminders, and clean oral/vertical/step writing zones.
enum MathCalcWorksheetRenderer {
    private static let a4Size = CGSize(width: 595.28, height: 841.89)

    static func renderPDF(
        session: MathCalcSessionPayload,
        showAnswers: Bool
    ) -> Data? {
        let data = NSMutableData()
        var mediaBox = CGRect(origin: .zero, size: a4Size)
        guard let consumer = CGDataConsumer(data: data as CFMutableData),
              let ctx = CGContext(consumer: consumer, mediaBox: &mediaBox, nil) else {
            return nil
        }

        let marginX: CGFloat = 40
        let marginTop: CGFloat = 40
        let marginBottom: CGFloat = 40
        let usableWidth = a4Size.width - marginX * 2

        let titleFont = NSFont.boldSystemFont(ofSize: 17)
        let subFont = NSFont.systemFont(ofSize: 10.5)
        let sectionFont = NSFont.boldSystemFont(ofSize: 12)
        let exprFont = NSFont.monospacedSystemFont(ofSize: 13, weight: .semibold)
        let ansFont = NSFont.monospacedSystemFont(ofSize: 12.5, weight: .bold)
        let hintFont = NSFont.systemFont(ofSize: 9.8)

        let inkColor = NSColor(calibratedWhite: 0.12, alpha: 1)
        let mutedColor = NSColor(calibratedWhite: 0.42, alpha: 1)
        let ansColor = NSColor(calibratedRed: 0.08, green: 0.50, blue: 0.36, alpha: 0.92)
        let ruleColor = NSColor(calibratedWhite: 0.72, alpha: 1)

        var pageIndex = 0
        var cursorY: CGFloat = 0

        func beginPage() {
            pageIndex += 1
            ctx.beginPDFPage(nil)
            let nsCtx = NSGraphicsContext(cgContext: ctx, flipped: true)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = nsCtx
            ctx.saveGState()
            ctx.translateBy(x: 0, y: a4Size.height)
            ctx.scaleBy(x: 1, y: -1)

            let batch = session.batchCode ?? ""
            let baseTitle = showAnswers ? "小芽靶向计算单 · 核对答案" : "小芽靶向计算单"
            (baseTitle as NSString).draw(
                at: CGPoint(x: marginX, y: marginTop),
                withAttributes: [.font: titleFont, .foregroundColor: inkColor]
            )
            if !batch.isEmpty {
                let badge = "批次码：\(batch)" as NSString
                let sz = badge.size(withAttributes: [.font: sectionFont])
                badge.draw(
                    at: CGPoint(x: a4Size.width - marginX - sz.width, y: marginTop + 3),
                    withAttributes: [.font: sectionFont, .foregroundColor: mutedColor]
                )
            }

            let mins = max(1, session.targetSeconds / 60)
            let meta = "日期：\(session.day)　共 \(session.totalCount) 题　目标：\(mins) 分钟　用时：______　对：____/\(session.totalCount)　第 \(pageIndex) 页"
            (meta as NSString).draw(
                at: CGPoint(x: marginX, y: marginTop + 24),
                withAttributes: [.font: subFont, .foregroundColor: mutedColor]
            )

            ctx.setStrokeColor(NSColor(calibratedWhite: 0.25, alpha: 1).cgColor)
            ctx.setLineWidth(1.1)
            ctx.move(to: CGPoint(x: marginX, y: marginTop + 42))
            ctx.addLine(to: CGPoint(x: a4Size.width - marginX, y: marginTop + 42))
            ctx.strokePath()

            cursorY = marginTop + 52

            if pageIndex == 1, let reminders = session.reminders, !reminders.isEmpty {
                let boxHeight: CGFloat = CGFloat(14 + reminders.count * 16)
                let boxRect = CGRect(x: marginX, y: cursorY, width: usableWidth, height: boxHeight)
                ctx.setFillColor(NSColor(calibratedWhite: 0.96, alpha: 1).cgColor)
                ctx.fill(boxRect)
                ctx.setStrokeColor(ruleColor.cgColor)
                ctx.setLineWidth(0.75)
                ctx.stroke(boxRect)

                var ry = cursorY + 6
                for (rIdx, line) in reminders.prefix(2).enumerated() {
                    let text = "避坑提醒 \(rIdx + 1)：\(line)" as NSString
                    text.draw(
                        in: CGRect(x: marginX + 10, y: ry, width: usableWidth - 20, height: 15),
                        withAttributes: [.font: hintFont, .foregroundColor: inkColor]
                    )
                    ry += 16
                }
                cursorY += boxHeight + 14
            }
        }

        func endPage() {
            let footer = "写完后放在桌拍摄像头下，打开「小芽数学 → 纸笔计算单」拍照秒批，错题自动回流拆解！" as NSString
            footer.draw(
                at: CGPoint(x: marginX, y: a4Size.height - marginBottom + 10),
                withAttributes: [.font: hintFont, .foregroundColor: mutedColor]
            )
            ctx.restoreGState()
            NSGraphicsContext.restoreGraphicsState()
            ctx.endPDFPage()
        }

        func ensureSpace(_ needed: CGFloat) {
            if cursorY + needed > a4Size.height - marginBottom - 6 {
                endPage()
                beginPage()
            }
        }

        func drawSectionTitle(_ text: String) {
            ensureSpace(28)
            (text as NSString).draw(
                at: CGPoint(x: marginX, y: cursorY),
                withAttributes: [.font: sectionFont, .foregroundColor: inkColor]
            )
            cursorY += 20
        }

        beginPage()

        let oralItems = session.items.filter { $0.resolvedLayoutStyle == "oral" }
        let verticalItems = session.items.filter { $0.resolvedLayoutStyle == "vertical" }
        let stepItems = session.items.filter { $0.resolvedLayoutStyle == "step" }

        // Section 1: Oral / Horizontal Calculation (3 columns)
        if !oralItems.isEmpty {
            drawSectionTitle("一、口算与加减拆算（直接写得数）")
            let cols = 3
            let colGap: CGFloat = 14
            let colW = (usableWidth - colGap * CGFloat(cols - 1)) / CGFloat(cols)
            let rowH: CGFloat = 34
            var i = 0
            while i < oralItems.count {
                ensureSpace(rowH)
                for col in 0 ..< cols where i + col < oralItems.count {
                    let item = oralItems[i + col]
                    let x = marginX + CGFloat(col) * (colW + colGap)
                    let label = "\(item.index + 1). \(item.expression) =" as NSString
                    label.draw(at: CGPoint(x: x, y: cursorY + 4), withAttributes: [.font: exprFont, .foregroundColor: inkColor])
                    let lineStart = x + min(colW - 44, label.size(withAttributes: [.font: exprFont]).width + 6)
                    ctx.setStrokeColor(ruleColor.cgColor)
                    ctx.setLineWidth(0.8)
                    ctx.move(to: CGPoint(x: lineStart, y: cursorY + 22))
                    ctx.addLine(to: CGPoint(x: x + colW - 4, y: cursorY + 22))
                    ctx.strokePath()
                    if showAnswers, let key = item.answerKey {
                        (key as NSString).draw(
                            at: CGPoint(x: lineStart + 6, y: cursorY + 4),
                            withAttributes: [.font: ansFont, .foregroundColor: ansColor]
                        )
                    }
                }
                cursorY += rowH
                i += cols
            }
            cursorY += 8
        }

        // Section 2: Vertical Calculation (2 columns with dotted alignment grid)
        if !verticalItems.isEmpty {
            drawSectionTitle("二、竖式笔算（请对齐数位，标出进位小数字或退位红点）")
            let cols = 2
            let colGap: CGFloat = 16
            let colW = (usableWidth - colGap) / 2
            let boxH: CGFloat = 104
            var i = 0
            while i < verticalItems.count {
                ensureSpace(boxH + 8)
                for col in 0 ..< cols where i + col < verticalItems.count {
                    let item = verticalItems[i + col]
                    let x = marginX + CGFloat(col) * (colW + colGap)
                    let rect = CGRect(x: x, y: cursorY, width: colW, height: boxH)
                    ctx.setStrokeColor(NSColor(calibratedWhite: 0.80, alpha: 1).cgColor)
                    ctx.setLineWidth(0.8)
                    ctx.stroke(rect)

                    // Subtle vertical alignment guide lines inside right portion of box
                    ctx.saveGState()
                    ctx.setStrokeColor(NSColor(calibratedWhite: 0.88, alpha: 1).cgColor)
                    ctx.setLineWidth(0.5)
                    ctx.setLineDash(phase: 0, lengths: [2, 2])
                    for g in 1 ... 4 {
                        let gx = x + colW - CGFloat(g) * 24 - 14
                        ctx.move(to: CGPoint(x: gx, y: cursorY + 26))
                        ctx.addLine(to: CGPoint(x: gx, y: cursorY + boxH - 8))
                    }
                    ctx.strokePath()
                    ctx.restoreGState()

                    let head = "\(item.index + 1). \(item.expression) = ________" as NSString
                    head.draw(at: CGPoint(x: x + 10, y: cursorY + 7), withAttributes: [.font: exprFont, .foregroundColor: inkColor])

                    if showAnswers, let key = item.answerKey {
                        ("答案：\(key)" as NSString).draw(
                            at: CGPoint(x: x + 12, y: cursorY + boxH - 22),
                            withAttributes: [.font: ansFont, .foregroundColor: ansColor]
                        )
                    }
                }
                cursorY += boxH + 8
                i += cols
            }
            cursorY += 8
        }

        // Section 3: Mixed Ops / Step-by-Step (2 columns with 2 = guide lines)
        if !stepItems.isEmpty {
            drawSectionTitle("三、脱式计算（先划第一步，再原位落抄）")
            let cols = 2
            let colGap: CGFloat = 16
            let colW = (usableWidth - colGap) / 2
            let boxH: CGFloat = 82
            var i = 0
            while i < stepItems.count {
                ensureSpace(boxH + 8)
                for col in 0 ..< cols where i + col < stepItems.count {
                    let item = stepItems[i + col]
                    let x = marginX + CGFloat(col) * (colW + colGap)
                    let rect = CGRect(x: x, y: cursorY, width: colW, height: boxH)
                    ctx.setStrokeColor(NSColor(calibratedWhite: 0.80, alpha: 1).cgColor)
                    ctx.setLineWidth(0.8)
                    ctx.stroke(rect)

                    let head = "\(item.index + 1). \(item.expression)" as NSString
                    head.draw(at: CGPoint(x: x + 10, y: cursorY + 7), withAttributes: [.font: exprFont, .foregroundColor: inkColor])

                    for lineIdx in 0 ..< 2 {
                        let ly = cursorY + 34 + CGFloat(lineIdx) * 24
                        ("=" as NSString).draw(at: CGPoint(x: x + 18, y: ly - 4), withAttributes: [.font: exprFont, .foregroundColor: mutedColor])
                        ctx.setStrokeColor(NSColor(calibratedWhite: 0.86, alpha: 1).cgColor)
                        ctx.setLineWidth(0.7)
                        ctx.move(to: CGPoint(x: x + 36, y: ly + 12))
                        ctx.addLine(to: CGPoint(x: x + colW - 14, y: ly + 12))
                        ctx.strokePath()
                    }
                    if showAnswers, let key = item.answerKey {
                        ("= \(key)" as NSString).draw(
                            at: CGPoint(x: x + colW - 84, y: cursorY + 54),
                            withAttributes: [.font: ansFont, .foregroundColor: ansColor]
                        )
                    }
                }
                cursorY += boxH + 8
                i += cols
            }
        }

        endPage()
        ctx.closePDF()
        return data as Data
    }

    static func printPDFData(_ data: Data) {
        guard let doc = PDFDocument(data: data) else { return }
        let printInfo = NSPrintInfo.shared.copy() as? NSPrintInfo ?? NSPrintInfo()
        printInfo.paperSize = NSSize(width: 595.28, height: 841.89)
        printInfo.horizontalPagination = .fit
        printInfo.verticalPagination = .automatic
        guard let op = doc.printOperation(for: printInfo, scalingMode: .pageScaleDownToFit, autoRotate: true) else { return }
        op.showsPrintPanel = true
        op.showsProgressPanel = true
        op.run()
    }

    static func savePDFData(_ data: Data, suggestedName: String) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.pdf]
        panel.nameFieldStringValue = suggestedName
        if panel.runModal() == .OK, let url = panel.url {
            try? data.write(to: url, options: .atomic)
        }
    }
}

struct MathCalcWorksheetPDFView: NSViewRepresentable {
    let data: Data

    func makeNSView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        view.displaysPageBreaks = true
        view.backgroundColor = .underPageBackgroundColor
        view.document = PDFDocument(data: data)
        return view
    }

    func updateNSView(_ nsView: PDFView, context: Context) {
        nsView.document = PDFDocument(data: data)
    }
}
