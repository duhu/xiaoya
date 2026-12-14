import AppKit
import PDFKit
import SwiftUI
import UniformTypeIdentifiers
import XiaoyaCore

/// Native CoreGraphics + PDFKit A4 "看拼音写词语" sheet renderer and preview modal
/// (aligned with ExamWorksheetPreviewSheet's live PDFKit + NSPrintOperation + NSSavePanel pattern).
enum ChineseStudyWorksheetRenderer {
    private static let a4Size = CGSize(width: 595.28, height: 841.89)

    static func renderPDF(
        items: [ChineseStudyDictationItem],
        day: StudyDay,
        showAnswers: Bool,
        fixRuleHint: String?,
        titleHint: String? = nil
    ) -> Data? {
        let data = NSMutableData()
        var mediaBox = CGRect(origin: .zero, size: a4Size)
        guard let consumer = CGDataConsumer(data: data as CFMutableData),
              let ctx = CGContext(consumer: consumer, mediaBox: &mediaBox, nil) else {
            return nil
        }

        let marginX: CGFloat = 42
        let marginTop: CGFloat = 46
        let marginBottom: CGFloat = 48
        let columns = 3
        let colGap: CGFloat = 18
        let rowHeight: CGFloat = 78
        let usableWidth = a4Size.width - marginX * 2
        let colWidth = (usableWidth - colGap * CGFloat(columns - 1)) / CGFloat(columns)

        let headerHeight: CGFloat = 58
        let itemsPerPage = max(columns, Int((a4Size.height - marginTop - marginBottom - headerHeight) / rowHeight) * columns)
        let pageTotal = max(1, (items.count + itemsPerPage - 1) / itemsPerPage)

        let titleFont = NSFont.boldSystemFont(ofSize: 17)
        let subFont = NSFont.systemFont(ofSize: 10.5)
        let pyFont = NSFont.systemFont(ofSize: 11.5, weight: .semibold)
        let kaiFont = NSFont(name: "STKaiti", size: 24) ?? NSFont.systemFont(ofSize: 22, weight: .medium)

        for pageIndex in 0..<pageTotal {
            ctx.beginPDFPage(nil)
            let nsContext = NSGraphicsContext(cgContext: ctx, flipped: true)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = nsContext

            // Flip coordinate system for top-down drawing
            ctx.saveGState()
            ctx.translateBy(x: 0, y: a4Size.height)
            ctx.scaleBy(x: 1, y: -1)

            // Header
            let cleanTitleHint = titleHint?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let baseTitle = cleanTitleHint.isEmpty ? "小芽每日看拼音写词语" : "小芽看拼音写词语 · \(cleanTitleHint)"
            let title = showAnswers ? "\(baseTitle) · 核对答案" : baseTitle
            (title as NSString).draw(
                at: CGPoint(x: marginX, y: marginTop),
                withAttributes: [.font: titleFont, .foregroundColor: NSColor(calibratedWhite: 0.12, alpha: 1)]
            )
            let subtitle = "日期：\(day.rawValue)　　共 \(items.count) 词　　姓名：____________　　错词：______　　第 \(pageIndex + 1)/\(pageTotal) 页"
            (subtitle as NSString).draw(
                at: CGPoint(x: marginX, y: marginTop + 26),
                withAttributes: [.font: subFont, .foregroundColor: NSColor(calibratedWhite: 0.38, alpha: 1)]
            )

            ctx.setStrokeColor(NSColor(calibratedWhite: 0.2, alpha: 1).cgColor)
            ctx.setLineWidth(1.2)
            ctx.move(to: CGPoint(x: marginX, y: marginTop + 46))
            ctx.addLine(to: CGPoint(x: a4Size.width - marginX, y: marginTop + 46))
            ctx.strokePath()

            let startIdx = pageIndex * itemsPerPage
            let endIdx = min(items.count, startIdx + itemsPerPage)
            let startY = marginTop + headerHeight + 10

            for offset in 0..<(endIdx - startIdx) {
                let item = items[startIdx + offset]
                let row = offset / columns
                let col = offset % columns
                let cellX = marginX + CGFloat(col) * (colWidth + colGap)
                let cellY = startY + CGFloat(row) * rowHeight

                let pyLabel = "\(startIdx + offset + 1). \(item.pinyin)"
                (pyLabel as NSString).draw(
                    at: CGPoint(x: cellX, y: cellY),
                    withAttributes: [.font: pyFont, .foregroundColor: NSColor(calibratedWhite: 0.18, alpha: 1)]
                )

                let chars = Array(item.text)
                let boxSide: CGFloat = min(38, (colWidth - CGFloat(max(0, chars.count - 1)) * 4) / CGFloat(max(1, chars.count)))
                let boxY = cellY + 20
                for (cIdx, ch) in chars.enumerated() {
                    let rect = CGRect(x: cellX + CGFloat(cIdx) * (boxSide + 4), y: boxY, width: boxSide, height: boxSide)
                    drawTianzige(ctx: ctx, rect: rect)
                    if showAnswers {
                        let s = String(ch) as NSString
                        let attrs: [NSAttributedString.Key: Any] = [
                            .font: kaiFont.withSize(boxSide * 0.66),
                            .foregroundColor: NSColor(calibratedRed: 0.08, green: 0.52, blue: 0.37, alpha: 0.88)
                        ]
                        let size = s.size(withAttributes: attrs)
                        s.draw(
                            at: CGPoint(x: rect.midX - size.width * 0.5, y: rect.midY - size.height * 0.52),
                            withAttributes: attrs
                        )
                    }
                }
            }

            if let hint = fixRuleHint, !hint.isEmpty {
                let footer = "今日写字小提醒：\(hint)（写错只划一条横线，不涂黑）"
                (footer as NSString).draw(
                    at: CGPoint(x: marginX, y: a4Size.height - marginBottom + 10),
                    withAttributes: [.font: subFont, .foregroundColor: NSColor(calibratedWhite: 0.42, alpha: 1)]
                )
            }

            ctx.restoreGState()
            NSGraphicsContext.restoreGraphicsState()
            ctx.endPDFPage()
        }

        ctx.closePDF()
        return data as Data
    }

    private static func drawTianzige(ctx: CGContext, rect: CGRect) {
        ctx.saveGState()
        ctx.setStrokeColor(NSColor(calibratedRed: 0.78, green: 0.36, blue: 0.29, alpha: 0.85).cgColor)
        ctx.setLineWidth(1.0)
        ctx.stroke(rect)

        ctx.setStrokeColor(NSColor(calibratedRed: 0.78, green: 0.36, blue: 0.29, alpha: 0.38).cgColor)
        ctx.setLineWidth(0.6)
        ctx.setLineDash(phase: 0, lengths: [2.5, 2.5])
        ctx.move(to: CGPoint(x: rect.minX, y: rect.midY))
        ctx.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        ctx.move(to: CGPoint(x: rect.midX, y: rect.minY))
        ctx.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        ctx.strokePath()
        ctx.restoreGState()
    }
}

private struct ChineseStudyPDFKitView: NSViewRepresentable {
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

struct ChineseStudyWorksheetPreviewSheet: View {
    let items: [ChineseStudyDictationItem]
    let day: StudyDay
    let fixRuleHint: String?
    var titleHint: String? = nil
    let onDismiss: () -> Void

    @State private var showAnswers = false
    @State private var pdfData: Data? = nil

    var body: some View {
        let cleanTitleHint = titleHint?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: "printer.fill")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(Color(red: 0.122, green: 0.478, blue: 0.361))
                VStack(alignment: .leading, spacing: 2) {
                    Text(cleanTitleHint.isEmpty ? "打印今日默写纸（A4）" : "打印默写纸（A4）· \(cleanTitleHint)")
                        .font(.system(size: 16, weight: .bold, design: .rounded))
                    Text("共 \(items.count) 个词 · 写完回屏幕点「对答案」")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Toggle("显示核对答案", isOn: $showAnswers)
                    .toggleStyle(.checkbox)
                    .font(.system(size: 13, weight: .medium))
                Button("存为 PDF") { savePDF() }
                    .buttonStyle(.bordered)
                Button("打印") { printPDF() }
                    .buttonStyle(.borderedProminent)
                Button("关闭") { onDismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .background(.bar)

            Divider()

            ZStack {
                Color(nsColor: .underPageBackgroundColor)
                if let pdfData {
                    ChineseStudyPDFKitView(data: pdfData)
                } else {
                    ProgressView("正在生成 A4 默写纸…")
                }
            }
            .frame(minWidth: 680, minHeight: 540)
        }
        .onAppear { regenerate() }
        .onChange(of: showAnswers) { _, _ in regenerate() }
    }

    private func regenerate() {
        pdfData = ChineseStudyWorksheetRenderer.renderPDF(
            items: items,
            day: day,
            showAnswers: showAnswers,
            fixRuleHint: fixRuleHint,
            titleHint: titleHint
        )
    }

    private func printPDF() {
        guard let pdfData, let doc = PDFDocument(data: pdfData) else { return }
        let printInfo = NSPrintInfo.shared.copy() as? NSPrintInfo ?? NSPrintInfo()
        printInfo.paperSize = NSSize(width: 595.28, height: 841.89)
        printInfo.horizontalPagination = .fit
        printInfo.verticalPagination = .automatic
        guard let op = doc.printOperation(for: printInfo, scalingMode: .pageScaleDownToFit, autoRotate: true) else { return }
        op.showsPrintPanel = true
        op.showsProgressPanel = true
        op.run()
    }

    private func savePDF() {
        guard let pdfData else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.pdf]
        let cleanTitleHint = titleHint?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        panel.nameFieldStringValue = cleanTitleHint.isEmpty
            ? "小芽默写单-\(day.rawValue).pdf"
            : "小芽默写单-\(cleanTitleHint)-\(day.rawValue).pdf"
        if panel.runModal() == .OK, let url = panel.url {
            try? pdfData.write(to: url, options: .atomic)
        }
    }
}
