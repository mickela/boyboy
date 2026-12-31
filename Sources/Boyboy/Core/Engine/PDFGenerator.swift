import AppKit
import CoreGraphics
import CoreText
import Foundation
import PDFKit

public enum PDFGeneratorError: LocalizedError, Sendable {
    case contextCreationFailed
    case writeFailed(String)

    public var errorDescription: String? {
        switch self {
        case .contextCreationFailed:
            return "Could not create CoreGraphics PDF context."
        case .writeFailed(let msg):
            return "PDF write failed: \(msg)"
        }
    }
}

public enum PDFGenerator {
    /// Generates a polished, editorial multi-page vector PDF natively on macOS using CoreText + CoreGraphics.
    /// Features a styled cover header banner, real bordered multi-column tables with proportional widths &
    /// automatic page-break header repetition, rich inline Markdown (bold/italic/code/links), and "Page X of Y" footers.
    public static func generatePDF(
        content: String,
        title: String? = nil,
        outputURL: URL
    ) throws -> (pageCount: Int, fileSize: Int64) {
        let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
        let plainMarkdown: String
        let lower = trimmed.lowercased()
        if lower.hasPrefix("<!doctype html") || lower.hasPrefix("<html") {
            plainMarkdown = stripHTMLToMarkdownLikeText(trimmed)
        } else {
            plainMarkdown = trimmed
        }

        let (bannerTitle, bodyMarkdown) = extractTitleAndBody(markdown: plainMarkdown, explicitTitle: title)
        let normalizedBody = bodyMarkdown
            .replacingOccurrences(of: "\\n", with: "\n")
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "₠₹", with: "₦")
        let blocks = parseBlocksWithTables(normalizedBody)

        try FileManager.default.createDirectory(
            at: outputURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )

        var mediaBox = CGRect(x: 0, y: 0, width: 612, height: 792)
        let dateString = Date.now.formatted(date: .long, time: .omitted)

        // Pass 1: dry-run layout to get exact total page count for "Page X of Y" footers
        let totalPages = renderLayout(
            blocks: blocks,
            bannerTitle: bannerTitle,
            dateString: dateString,
            mediaBox: mediaBox,
            totalPages: 1,
            context: nil
        )

        // Pass 2: draw actual PDF pages
        guard let pdfContext = CGContext(outputURL as CFURL, mediaBox: &mediaBox, nil) else {
            throw PDFGeneratorError.contextCreationFailed
        }

        _ = renderLayout(
            blocks: blocks,
            bannerTitle: bannerTitle,
            dateString: dateString,
            mediaBox: mediaBox,
            totalPages: totalPages,
            context: pdfContext
        )

        pdfContext.closePDF()

        let verifiedPages = PDFDocument(url: outputURL)?.pageCount ?? totalPages
        let fileSize = (try? FileManager.default.attributesOfItem(atPath: outputURL.path)[.size] as? Int64) ?? 0
        return (verifiedPages, fileSize)
    }

    // MARK: - Block-by-Block Flow Layout Engine

    private static func renderLayout(
        blocks: [RichBlock],
        bannerTitle: String,
        dateString: String,
        mediaBox: CGRect,
        totalPages: Int,
        context ctx: CGContext?
    ) -> Int {
        let marginX: CGFloat = 48
        let marginBottom: CGFloat = 54
        let marginTopNormal: CGFloat = 46
        let headerBandHeight: CGFloat = 90
        let contentWidth = mediaBox.width - marginX * 2

        let bodyFont = NSFont(name: "AvenirNext-Regular", size: 10.5) ?? NSFont.systemFont(ofSize: 10.5)
        let boldFont = NSFont(name: "AvenirNext-DemiBold", size: 10.5) ?? NSFont.boldSystemFont(ofSize: 10.5)
        let italicFont = NSFont(name: "AvenirNext-Italic", size: 10.5) ?? NSFontManager.shared.convert(bodyFont, toHaveTrait: .italicFontMask)
        let monoFont = NSFont.monospacedSystemFont(ofSize: 9.5, weight: .regular)

        let bodyColor = NSColor(calibratedWhite: 0.14, alpha: 1.0)
        let headingColor = NSColor(calibratedRed: 0.10, green: 0.14, blue: 0.21, alpha: 1.0)
        let accentColor = NSColor(calibratedRed: 0.20, green: 0.44, blue: 0.38, alpha: 1.0)
        let mutedColor = NSColor(calibratedWhite: 0.36, alpha: 1.0)

        var currentPage = 0
        var currentY: CGFloat = 0

        func startNewPage() {
            if currentPage > 0, let ctx {
                drawFooter(
                    in: ctx,
                    pageWidth: mediaBox.width,
                    marginX: marginX,
                    title: bannerTitle,
                    pageNumber: currentPage,
                    totalPages: totalPages
                )
                ctx.endPDFPage()
            }

            currentPage += 1
            if let ctx {
                ctx.beginPDFPage(nil)
                ctx.textMatrix = .identity
            }

            if currentPage == 1 {
                if let ctx {
                    drawHeaderBanner(
                        in: ctx,
                        pageWidth: mediaBox.width,
                        pageHeight: mediaBox.height,
                        bandHeight: headerBandHeight,
                        marginX: marginX,
                        title: bannerTitle,
                        subtitle: dateString
                    )
                }
                currentY = mediaBox.height - headerBandHeight - 20
            } else {
                if let ctx {
                    ctx.setFillColor(CGColor(red: 0.10, green: 0.13, blue: 0.19, alpha: 1.0))
                    ctx.fill(CGRect(x: 0, y: mediaBox.height - 6, width: mediaBox.width, height: 6))
                }
                currentY = mediaBox.height - marginTopNormal
            }
        }

        func drawFlowingText(_ attributed: NSAttributedString, x: CGFloat, width: CGFloat, spacingAfter: CGFloat) {
            guard attributed.length > 0 else { return }
            let framesetter = CTFramesetterCreateWithAttributedString(attributed)
            var loc: CFIndex = 0

            while loc < attributed.length {
                let availableH = currentY - marginBottom
                if availableH < 28 {
                    startNewPage()
                }
                let remaining = CFRange(location: loc, length: attributed.length - loc)
                let suggested = CTFramesetterSuggestFrameSizeWithConstraints(
                    framesetter,
                    remaining,
                    nil,
                    CGSize(width: width, height: CGFloat.greatestFiniteMagnitude),
                    nil
                )
                let availNow = currentY - marginBottom
                let drawHeight = min(ceil(suggested.height) + 2, availNow)
                let rect = CGRect(x: x, y: currentY - drawHeight, width: width, height: drawHeight)
                let path = CGMutablePath()
                path.addRect(rect)
                let frame = CTFramesetterCreateFrame(framesetter, CFRange(location: loc, length: 0), path, nil)
                let visible = CTFrameGetVisibleStringRange(frame)

                if visible.length <= 0 {
                    // Doesn't fit on remaining page; move to fresh page
                    startNewPage()
                    continue
                }

                if let ctx {
                    CTFrameDraw(frame, ctx)
                }

                loc += visible.length
                if loc < attributed.length {
                    startNewPage()
                } else {
                    currentY -= (ceil(suggested.height) + spacingAfter)
                }
            }
        }

        func drawRealTable(headers: [String], rows: [[String]]) {
            let colCount = max(headers.count, rows.map(\.count).max() ?? 1)
            guard colCount > 0 else { return }

            let normalizedHeaders = (0..<colCount).map { $0 < headers.count ? headers[$0] : "" }
            let normalizedRows = rows.map { row in
                (0..<colCount).map { $0 < row.count ? row[$0] : "" }
            }

            let colWidths = computeColumnWidths(
                headers: normalizedHeaders,
                rows: normalizedRows,
                totalWidth: contentWidth
            )

            let cellPadX: CGFloat = 7
            let cellPadY: CGFloat = 6
            let tableFontSize: CGFloat = colCount >= 4 ? 9.0 : 9.8
            let tableBodyFont = NSFont(name: "AvenirNext-Regular", size: tableFontSize) ?? NSFont.systemFont(ofSize: tableFontSize)
            let tableBoldFont = NSFont(name: "AvenirNext-DemiBold", size: tableFontSize) ?? NSFont.boldSystemFont(ofSize: tableFontSize)
            let tableHeaderFont = NSFont(name: "AvenirNext-Bold", size: tableFontSize) ?? NSFont.boldSystemFont(ofSize: tableFontSize)
            let tableItalicFont = NSFont(name: "AvenirNext-Italic", size: tableFontSize) ?? italicFont
            let tableMonoFont = NSFont.monospacedSystemFont(ofSize: tableFontSize - 0.5, weight: .regular)
            let cellPara = paragraphStyle(lineSpacing: 2.5, spaceBefore: 0, spaceAfter: 0)

            func buildCellAttr(_ text: String, isHeader: Bool) -> NSAttributedString {
                inlineAttributed(
                    text,
                    baseFont: isHeader ? tableHeaderFont : tableBodyFont,
                    boldFont: isHeader ? tableHeaderFont : tableBoldFont,
                    italicFont: tableItalicFont,
                    monoFont: tableMonoFont,
                    color: isHeader ? NSColor.white : bodyColor,
                    accentColor: isHeader ? NSColor.white : accentColor,
                    paragraphStyle: cellPara
                )
            }

            func measureRowHeight(_ cells: [NSAttributedString]) -> CGFloat {
                var maxH: CGFloat = 14
                for (c, attr) in cells.enumerated() where c < colWidths.count {
                    let innerW = max(16, colWidths[c] - cellPadX * 2)
                    let fs = CTFramesetterCreateWithAttributedString(attr)
                    let size = CTFramesetterSuggestFrameSizeWithConstraints(
                        fs,
                        CFRange(location: 0, length: attr.length),
                        nil,
                        CGSize(width: innerW, height: CGFloat.greatestFiniteMagnitude),
                        nil
                    )
                    maxH = max(maxH, ceil(size.height))
                }
                return maxH + cellPadY * 2
            }

            func drawRow(_ cells: [NSAttributedString], rowHeight: CGFloat, isHeader: Bool, isAlternate: Bool) {
                let rowTop = currentY
                let rowBottom = currentY - rowHeight
                let rowRect = CGRect(x: marginX, y: rowBottom, width: contentWidth, height: rowHeight)

                if let ctx {
                    // Row background fill
                    if isHeader {
                        ctx.setFillColor(CGColor(red: 0.12, green: 0.16, blue: 0.23, alpha: 1.0))
                        ctx.fill(rowRect)
                    } else if isAlternate {
                        ctx.setFillColor(CGColor(red: 0.965, green: 0.973, blue: 0.985, alpha: 1.0))
                        ctx.fill(rowRect)
                    } else {
                        ctx.setFillColor(CGColor(gray: 1.0, alpha: 1.0))
                        ctx.fill(rowRect)
                    }

                    // Crisp outer & vertical cell borders
                    ctx.setStrokeColor(isHeader
                        ? CGColor(red: 0.20, green: 0.26, blue: 0.35, alpha: 1.0)
                        : CGColor(red: 0.86, green: 0.89, blue: 0.92, alpha: 1.0))
                    ctx.setLineWidth(0.6)
                    ctx.stroke(rowRect)

                    var cellX = marginX
                    for (c, attr) in cells.enumerated() where c < colWidths.count {
                        let w = colWidths[c]
                        if c > 0 {
                            ctx.move(to: CGPoint(x: cellX, y: rowBottom))
                            ctx.addLine(to: CGPoint(x: cellX, y: rowTop))
                            ctx.strokePath()
                        }

                        let textRect = CGRect(
                            x: cellX + cellPadX,
                            y: rowBottom + cellPadY,
                            width: max(12, w - cellPadX * 2),
                            height: max(10, rowHeight - cellPadY * 2)
                        )
                        drawSingleFrame(attr, in: textRect, context: ctx)
                        cellX += w
                    }
                }
                currentY = rowBottom
            }

            let headerAttrs = normalizedHeaders.map { buildCellAttr($0, isHeader: true) }
            let headerHeight = measureRowHeight(headerAttrs)

            // Leave slight breathing room before table
            currentY -= 6

            // Ensure at least header + first row fit before starting the table
            let firstRowHeight = normalizedRows.first.map { row in
                measureRowHeight(row.map { buildCellAttr($0, isHeader: false) })
            } ?? 24

            if currentY - (headerHeight + firstRowHeight) < marginBottom {
                startNewPage()
            }

            drawRow(headerAttrs, rowHeight: headerHeight, isHeader: true, isAlternate: false)

            for (rIdx, row) in normalizedRows.enumerated() {
                let rowAttrs = row.map { buildCellAttr($0, isHeader: false) }
                let rowH = measureRowHeight(rowAttrs)

                if currentY - rowH < marginBottom {
                    startNewPage()
                    drawRow(headerAttrs, rowHeight: headerHeight, isHeader: true, isAlternate: false)
                }

                drawRow(rowAttrs, rowHeight: rowH, isHeader: false, isAlternate: rIdx % 2 == 1)
            }

            currentY -= 12
        }

        // Start Page 1
        startNewPage()

        for (index, block) in blocks.enumerated() {
            switch block {
            case .heading(let level, let text):
                let size: CGFloat = switch level {
                case 1: 17.5
                case 2: 13.5
                case 3: 11.5
                default: 11
                }
                let font = NSFont(name: level <= 2 ? "AvenirNext-Bold" : "AvenirNext-DemiBold", size: size)
                    ?? NSFont.boldSystemFont(ofSize: size)
                let spaceBefore: CGFloat = index == 0 ? 0 : (level <= 2 ? 14 : 9)
                currentY -= spaceBefore
                if currentY - 36 < marginBottom {
                    startNewPage()
                }

                let style = paragraphStyle(lineSpacing: 3, spaceBefore: 0, spaceAfter: 0)
                let attr = NSMutableAttributedString()
                if level == 2 {
                    attr.append(NSAttributedString(
                        string: "▪  ",
                        attributes: [.font: font, .foregroundColor: accentColor, .paragraphStyle: style]
                    ))
                }
                attr.append(inlineAttributed(
                    text,
                    baseFont: font,
                    boldFont: font,
                    italicFont: italicFont,
                    monoFont: monoFont,
                    color: headingColor,
                    accentColor: accentColor,
                    paragraphStyle: style
                ))
                drawFlowingText(attr, x: marginX, width: contentWidth, spacingAfter: 6)

            case .paragraph(let text):
                let style = paragraphStyle(lineSpacing: 4.5, spaceBefore: 0, spaceAfter: 0)
                let attr = inlineAttributed(
                    text,
                    baseFont: bodyFont,
                    boldFont: boldFont,
                    italicFont: italicFont,
                    monoFont: monoFont,
                    color: bodyColor,
                    accentColor: accentColor,
                    paragraphStyle: style
                )
                drawFlowingText(attr, x: marginX, width: contentWidth, spacingAfter: 8)

            case .bulletItem(let indent, let text):
                let left = CGFloat(indent) * 14 + 8
                let style = paragraphStyle(lineSpacing: 4, spaceBefore: 0, spaceAfter: 0, headIndent: 12, firstLineIndent: 0)
                let attr = NSMutableAttributedString(
                    string: "•  ",
                    attributes: [.font: boldFont, .foregroundColor: accentColor, .paragraphStyle: style]
                )
                attr.append(inlineAttributed(
                    text,
                    baseFont: bodyFont,
                    boldFont: boldFont,
                    italicFont: italicFont,
                    monoFont: monoFont,
                    color: bodyColor,
                    accentColor: accentColor,
                    paragraphStyle: style
                ))
                drawFlowingText(attr, x: marginX + left, width: contentWidth - left, spacingAfter: 5)

            case .numberedItem(let indent, let number, let text):
                let left = CGFloat(indent) * 14 + 8
                let style = paragraphStyle(lineSpacing: 4, spaceBefore: 0, spaceAfter: 0, headIndent: 18, firstLineIndent: 0)
                let attr = NSMutableAttributedString(
                    string: "\(number).  ",
                    attributes: [.font: boldFont, .foregroundColor: accentColor, .paragraphStyle: style]
                )
                attr.append(inlineAttributed(
                    text,
                    baseFont: bodyFont,
                    boldFont: boldFont,
                    italicFont: italicFont,
                    monoFont: monoFont,
                    color: bodyColor,
                    accentColor: accentColor,
                    paragraphStyle: style
                ))
                drawFlowingText(attr, x: marginX + left, width: contentWidth - left, spacingAfter: 5)

            case .blockquote(let text):
                let style = paragraphStyle(lineSpacing: 4, spaceBefore: 0, spaceAfter: 0)
                let attr = inlineAttributed(
                    text,
                    baseFont: italicFont,
                    boldFont: boldFont,
                    italicFont: italicFont,
                    monoFont: monoFont,
                    color: mutedColor,
                    accentColor: accentColor,
                    paragraphStyle: style
                )
                let startY = currentY
                drawFlowingText(attr, x: marginX + 14, width: contentWidth - 18, spacingAfter: 8)
                if let ctx, startY > currentY + 8 {
                    ctx.setFillColor(CGColor(red: 0.36, green: 0.56, blue: 0.49, alpha: 0.8))
                    ctx.fill(CGRect(x: marginX + 4, y: currentY + 8, width: 2.5, height: startY - (currentY + 8)))
                }

            case .table(let headers, let rows):
                drawRealTable(headers: headers, rows: rows)

            case .divider:
                currentY -= 6
                if currentY < marginBottom + 10 { startNewPage() }
                if let ctx {
                    ctx.setStrokeColor(CGColor(gray: 0.84, alpha: 1.0))
                    ctx.setLineWidth(0.75)
                    ctx.move(to: CGPoint(x: marginX, y: currentY))
                    ctx.addLine(to: CGPoint(x: marginX + contentWidth, y: currentY))
                    ctx.strokePath()
                }
                currentY -= 10

            case .code(_, let code):
                let style = paragraphStyle(lineSpacing: 3, spaceBefore: 0, spaceAfter: 0)
                let attr = NSAttributedString(
                    string: code,
                    attributes: [
                        .font: monoFont,
                        .foregroundColor: bodyColor,
                        .backgroundColor: NSColor(calibratedWhite: 0.95, alpha: 1.0),
                        .paragraphStyle: style
                    ]
                )
                drawFlowingText(attr, x: marginX + 8, width: contentWidth - 16, spacingAfter: 8)
            }
        }

        // Close final page
        if let ctx {
            drawFooter(
                in: ctx,
                pageWidth: mediaBox.width,
                marginX: marginX,
                title: bannerTitle,
                pageNumber: currentPage,
                totalPages: totalPages
            )
            ctx.endPDFPage()
        }

        return currentPage
    }

    /// Allocates proportional column widths based on natural text length so narrow ID/number columns
    /// don't waste space and wide description columns have plenty of room.
    private static func computeColumnWidths(
        headers: [String],
        rows: [[String]],
        totalWidth: CGFloat
    ) -> [CGFloat] {
        let colCount = headers.count
        guard colCount > 0 else { return [] }
        if colCount == 1 { return [totalWidth] }

        var weights: [CGFloat] = Array(repeating: 1.0, count: colCount)
        for c in 0..<colCount {
            let headerClean = stripInlineMarkers(headers[c])
            let cellLengths = rows.map { c < $0.count ? stripInlineMarkers($0[c]).count : 0 }
            let sortedLens = cellLengths.sorted()
            let p75 = sortedLens.isEmpty ? 0 : sortedLens[min(sortedLens.count - 1, Int(Double(sortedLens.count) * 0.75))]
            let repLen = max(headerClean.count, p75)
            // Dampen extremes with sqrt while keeping very short columns (like S/NO, #) compact
            if repLen <= 5 {
                weights[c] = 1.4
            } else {
                weights[c] = max(2.2, sqrt(CGFloat(repLen)) * 1.35)
            }
        }

        let sumWeights = weights.reduce(0, +)
        var widths = weights.map { (totalWidth * ($0 / sumWeights)) }

        // Enforce sane minimum width per column
        let minColWidth: CGFloat = colCount >= 5 ? 36 : 42
        var deficit: CGFloat = 0
        for c in 0..<colCount where widths[c] < minColWidth {
            deficit += (minColWidth - widths[c])
            widths[c] = minColWidth
        }
        if deficit > 0 {
            let flexibleIndices = (0..<colCount).filter { widths[$0] > minColWidth + 20 }
            let share = deficit / CGFloat(max(1, flexibleIndices.count))
            for idx in flexibleIndices {
                widths[idx] = max(minColWidth, widths[idx] - share)
            }
        }

        // Normalize rounding so columns sum exactly to totalWidth
        let actualSum = widths.reduce(0, +)
        if actualSum > 0, let last = widths.indices.last {
            widths[last] += (totalWidth - actualSum)
        }
        return widths
    }

    private static func stripInlineMarkers(_ text: String) -> String {
        text
            .replacingOccurrences(of: "**", with: "")
            .replacingOccurrences(of: "`", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - Header & Footer Drawing

    private static func drawHeaderBanner(
        in ctx: CGContext,
        pageWidth: CGFloat,
        pageHeight: CGFloat,
        bandHeight: CGFloat,
        marginX: CGFloat,
        title: String,
        subtitle: String
    ) {
        let bannerRect = CGRect(x: 0, y: pageHeight - bandHeight, width: pageWidth, height: bandHeight)
        ctx.setFillColor(CGColor(red: 0.10, green: 0.13, blue: 0.19, alpha: 1.0))
        ctx.fill(bannerRect)

        ctx.setFillColor(CGColor(red: 0.36, green: 0.56, blue: 0.49, alpha: 1.0))
        ctx.fill(CGRect(x: 0, y: pageHeight - bandHeight, width: pageWidth, height: 3.5))

        let titleFont = NSFont(name: "AvenirNext-Bold", size: 19) ?? NSFont.boldSystemFont(ofSize: 19)
        let titleAttr = NSAttributedString(
            string: title,
            attributes: [.font: titleFont, .foregroundColor: NSColor.white]
        )
        let titleRect = CGRect(x: marginX, y: pageHeight - bandHeight + 28, width: pageWidth - marginX * 2, height: 42)
        drawSingleFrame(titleAttr, in: titleRect, context: ctx)

        let subFont = NSFont(name: "AvenirNext-Medium", size: 9) ?? NSFont.systemFont(ofSize: 9)
        let subAttr = NSAttributedString(
            string: subtitle.uppercased(),
            attributes: [.font: subFont, .foregroundColor: NSColor(calibratedWhite: 0.78, alpha: 1.0)]
        )
        let subRect = CGRect(x: marginX, y: pageHeight - bandHeight + 11, width: pageWidth - marginX * 2, height: 16)
        drawSingleFrame(subAttr, in: subRect, context: ctx)
    }

    private static func drawFooter(
        in ctx: CGContext,
        pageWidth: CGFloat,
        marginX: CGFloat,
        title: String,
        pageNumber: Int,
        totalPages: Int
    ) {
        ctx.setStrokeColor(CGColor(gray: 0.85, alpha: 1.0))
        ctx.setLineWidth(0.75)
        ctx.move(to: CGPoint(x: marginX, y: 38))
        ctx.addLine(to: CGPoint(x: pageWidth - marginX, y: 38))
        ctx.strokePath()

        let footerFont = NSFont(name: "AvenirNext-Regular", size: 8.5) ?? NSFont.systemFont(ofSize: 8.5)
        let footerColor = NSColor(calibratedWhite: 0.48, alpha: 1.0)

        let footerTitle = title.count > 54 ? (String(title.prefix(53)) + "…") : title
        let leftAttr = NSAttributedString(
            string: footerTitle,
            attributes: [.font: footerFont, .foregroundColor: footerColor]
        )
        drawSingleFrame(leftAttr, in: CGRect(x: marginX, y: 17, width: 320, height: 16), context: ctx)

        let rightStyle = NSMutableParagraphStyle()
        rightStyle.alignment = .right
        let rightAttr = NSAttributedString(
            string: "Page \(pageNumber) of \(totalPages)",
            attributes: [.font: footerFont, .foregroundColor: footerColor, .paragraphStyle: rightStyle]
        )
        drawSingleFrame(rightAttr, in: CGRect(x: pageWidth - marginX - 120, y: 17, width: 120, height: 16), context: ctx)
    }

    private static func drawSingleFrame(_ attr: NSAttributedString, in rect: CGRect, context: CGContext) {
        let framesetter = CTFramesetterCreateWithAttributedString(attr)
        let path = CGMutablePath()
        path.addRect(rect)
        let frame = CTFramesetterCreateFrame(framesetter, CFRange(location: 0, length: attr.length), path, nil)
        CTFrameDraw(frame, context)
    }

    private static func extractTitleAndBody(markdown: String, explicitTitle: String?) -> (String, String) {
        let lines = markdown.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        if let firstNonEmptyIdx = lines.firstIndex(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) {
            let firstLine = lines[firstNonEmptyIdx].trimmingCharacters(in: .whitespaces)
            if firstLine.hasPrefix("# ") {
                let headingTitle = String(firstLine.dropFirst(2)).trimmingCharacters(in: .whitespaces)
                var remaining = lines
                remaining.remove(at: firstNonEmptyIdx)
                let chosenTitle = (explicitTitle?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
                    ? explicitTitle!.trimmingCharacters(in: .whitespacesAndNewlines)
                    : headingTitle
                return (chosenTitle, remaining.joined(separator: "\n"))
            }
        }
        let fallback = (explicitTitle?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
            ? explicitTitle!.trimmingCharacters(in: .whitespacesAndNewlines)
            : "Document"
        return (fallback, markdown)
    }

    // MARK: - Attributed Document Builder (Used by DOCX Generator)

    public static func buildAttributedDocument(markdown: String, title: String?) -> NSAttributedString {
        let normalizedMarkdown = markdown
            .replacingOccurrences(of: "\\n", with: "\n")
            .replacingOccurrences(of: "\r\n", with: "\n")

        let blocks = parseBlocksWithTables(normalizedMarkdown)
        let result = NSMutableAttributedString()

        let bodyFont = NSFont(name: "AvenirNext-Regular", size: 11) ?? NSFont.systemFont(ofSize: 11)
        let boldFont = NSFont(name: "AvenirNext-DemiBold", size: 11) ?? NSFont.boldSystemFont(ofSize: 11)
        let italicFont = NSFont(name: "AvenirNext-Italic", size: 11) ?? NSFontManager.shared.convert(bodyFont, toHaveTrait: .italicFontMask)
        let monoFont = NSFont.monospacedSystemFont(ofSize: 9.5, weight: .regular)

        let bodyColor = NSColor(calibratedWhite: 0.14, alpha: 1.0)
        let headingColor = NSColor(calibratedRed: 0.10, green: 0.14, blue: 0.21, alpha: 1.0)
        let accentColor = NSColor(calibratedRed: 0.20, green: 0.44, blue: 0.38, alpha: 1.0)
        let mutedColor = NSColor(calibratedWhite: 0.36, alpha: 1.0)

        if let title, !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let h1Font = NSFont(name: "AvenirNext-Bold", size: 20) ?? NSFont.boldSystemFont(ofSize: 20)
            let style = paragraphStyle(lineSpacing: 4, spaceBefore: 0, spaceAfter: 12)
            result.append(NSAttributedString(
                string: title.trimmingCharacters(in: .whitespacesAndNewlines) + "\n",
                attributes: [.font: h1Font, .foregroundColor: headingColor, .paragraphStyle: style]
            ))
        }

        for (index, block) in blocks.enumerated() {
            switch block {
            case .heading(let level, let text):
                let size: CGFloat = level == 1 ? 18 : (level == 2 ? 14 : 12)
                let font = NSFont(name: level <= 2 ? "AvenirNext-Bold" : "AvenirNext-DemiBold", size: size) ?? NSFont.boldSystemFont(ofSize: size)
                let style = paragraphStyle(lineSpacing: 3.5, spaceBefore: index == 0 ? 0 : 12, spaceAfter: 5)
                result.append(inlineAttributed(text + "\n", baseFont: font, boldFont: font, italicFont: italicFont, monoFont: monoFont, color: headingColor, accentColor: accentColor, paragraphStyle: style))
            case .paragraph(let text):
                let style = paragraphStyle(lineSpacing: 5, spaceBefore: 0, spaceAfter: 8)
                result.append(inlineAttributed(text + "\n", baseFont: bodyFont, boldFont: boldFont, italicFont: italicFont, monoFont: monoFont, color: bodyColor, accentColor: accentColor, paragraphStyle: style))
            case .bulletItem(let indent, let text):
                let left = CGFloat(indent) * 14 + 12
                let style = paragraphStyle(lineSpacing: 4.5, spaceBefore: 0, spaceAfter: 4.5, headIndent: left + 12, firstLineIndent: left)
                result.append(inlineAttributed("•  " + text + "\n", baseFont: bodyFont, boldFont: boldFont, italicFont: italicFont, monoFont: monoFont, color: bodyColor, accentColor: accentColor, paragraphStyle: style))
            case .numberedItem(let indent, let number, let text):
                let left = CGFloat(indent) * 14 + 12
                let style = paragraphStyle(lineSpacing: 4.5, spaceBefore: 0, spaceAfter: 4.5, headIndent: left + 18, firstLineIndent: left)
                result.append(inlineAttributed("\(number).  " + text + "\n", baseFont: bodyFont, boldFont: boldFont, italicFont: italicFont, monoFont: monoFont, color: bodyColor, accentColor: accentColor, paragraphStyle: style))
            case .blockquote(let text):
                let style = paragraphStyle(lineSpacing: 4.5, spaceBefore: 4, spaceAfter: 8, headIndent: 16, firstLineIndent: 16)
                result.append(inlineAttributed("“\(text)”\n", baseFont: italicFont, boldFont: boldFont, italicFont: italicFont, monoFont: monoFont, color: mutedColor, accentColor: accentColor, paragraphStyle: style))
            case .table(let headers, let rows):
                let style = paragraphStyle(lineSpacing: 3, spaceBefore: 4, spaceAfter: 4)
                result.append(inlineAttributed(headers.joined(separator: "  |  ") + "\n", baseFont: boldFont, boldFont: boldFont, italicFont: italicFont, monoFont: monoFont, color: headingColor, accentColor: accentColor, paragraphStyle: style))
                for row in rows {
                    result.append(inlineAttributed(row.joined(separator: "  |  ") + "\n", baseFont: bodyFont, boldFont: boldFont, italicFont: italicFont, monoFont: monoFont, color: bodyColor, accentColor: accentColor, paragraphStyle: style))
                }
            case .divider:
                let style = paragraphStyle(lineSpacing: 2, spaceBefore: 6, spaceAfter: 8)
                result.append(NSAttributedString(string: "────────────────────────────────────────\n", attributes: [.font: monoFont, .foregroundColor: NSColor.lightGray, .paragraphStyle: style]))
            case .code(_, let code):
                let style = paragraphStyle(lineSpacing: 3, spaceBefore: 4, spaceAfter: 8, headIndent: 10, firstLineIndent: 10)
                result.append(NSAttributedString(string: code + "\n", attributes: [.font: monoFont, .foregroundColor: bodyColor, .paragraphStyle: style]))
            }
        }
        return result
    }

    // MARK: - Block & Table Parser

    private enum RichBlock {
        case heading(level: Int, text: String)
        case paragraph(String)
        case bulletItem(indent: Int, text: String)
        case numberedItem(indent: Int, number: String, text: String)
        case blockquote(String)
        case table(headers: [String], rows: [[String]])
        case divider
        case code(language: String, code: String)
    }

    private static func parseBlocksWithTables(_ markdown: String) -> [RichBlock] {
        let lines = markdown.components(separatedBy: "\n")
        var result: [RichBlock] = []
        var buffer: [String] = []
        var i = 0

        func flushBuffer() {
            guard !buffer.isEmpty else { return }
            let parsed = MarkdownBlockParser.parse(buffer.joined(separator: "\n"))
            for b in parsed {
                switch b {
                case .heading(let l, let t): result.append(.heading(level: l, text: t))
                case .paragraph(let t): result.append(.paragraph(t))
                case .bulletItem(let ind, let t): result.append(.bulletItem(indent: ind, text: t))
                case .numberedItem(let ind, let n, let t): result.append(.numberedItem(indent: ind, number: n, text: t))
                case .blockquote(let t): result.append(.blockquote(t))
                case .divider: result.append(.divider)
                case .code(let lang, let c): result.append(.code(language: lang, code: c))
                }
            }
            buffer = []
        }

        var lastTableHeaders: [String] = []

        while i < lines.count {
            let line = lines[i].trimmingCharacters(in: .whitespaces)
            // Case 1: Standard Markdown table with |---| separator line
            if line.contains("|"),
               i + 1 < lines.count,
               isTableSeparator(lines[i + 1].trimmingCharacters(in: .whitespaces)) {
                flushBuffer()
                let headers = splitTableRow(line)
                lastTableHeaders = headers
                i += 2
                var rows: [[String]] = []
                while i < lines.count {
                    let rowLine = lines[i].trimmingCharacters(in: .whitespaces)
                    guard rowLine.contains("|") && !rowLine.isEmpty else { break }
                    if isTableSeparator(rowLine) { i += 1; continue }
                    rows.append(splitTableRow(rowLine))
                    i += 1
                }
                result.append(.table(headers: headers, rows: rows))
            }
            // Case 2: Continuation / headerless pipe table (2+ consecutive | ... | lines)
            else if isPipeTableRow(line),
                    i + 1 < lines.count,
                    isPipeTableRow(lines[i + 1].trimmingCharacters(in: .whitespaces)) {
                flushBuffer()
                var rows: [[String]] = []
                while i < lines.count {
                    let rowLine = lines[i].trimmingCharacters(in: .whitespaces)
                    guard isPipeTableRow(rowLine) else { break }
                    if isTableSeparator(rowLine) { i += 1; continue }
                    rows.append(splitTableRow(rowLine))
                    i += 1
                }
                let colCount = rows.map(\.count).max() ?? 1
                let headers: [String]
                if lastTableHeaders.count == colCount {
                    headers = lastTableHeaders
                } else {
                    headers = rows.first ?? []
                    if !rows.isEmpty { rows.removeFirst() }
                }
                result.append(.table(headers: headers, rows: rows))
            } else {
                buffer.append(lines[i])
                i += 1
            }
        }
        flushBuffer()
        return result
    }

    private static func isPipeTableRow(_ line: String) -> Bool {
        guard !line.isEmpty else { return false }
        let pipeCount = line.filter { $0 == "|" }.count
        return pipeCount >= 2 && (line.hasPrefix("|") || line.hasSuffix("|"))
    }

    private static func isTableSeparator(_ line: String) -> Bool {
        guard line.contains("|") && line.contains("-") else { return false }
        let stripped = line.replacingOccurrences(of: "|", with: "")
            .replacingOccurrences(of: "-", with: "")
            .replacingOccurrences(of: ":", with: "")
            .trimmingCharacters(in: .whitespaces)
        return stripped.isEmpty
    }

    private static func splitTableRow(_ line: String) -> [String] {
        var trimmed = line.trimmingCharacters(in: .whitespaces)
        if trimmed.hasPrefix("|") { trimmed.removeFirst() }
        if trimmed.hasSuffix("|") { trimmed.removeLast() }
        return trimmed.components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) }
    }

    private static func paragraphStyle(
        lineSpacing: CGFloat,
        spaceBefore: CGFloat,
        spaceAfter: CGFloat,
        headIndent: CGFloat = 0,
        firstLineIndent: CGFloat = 0
    ) -> NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        style.lineSpacing = lineSpacing
        style.paragraphSpacingBefore = spaceBefore
        style.paragraphSpacing = spaceAfter
        style.headIndent = headIndent
        style.firstLineHeadIndent = firstLineIndent
        return style
    }

    private static func inlineAttributed(
        _ raw: String,
        baseFont: NSFont,
        boldFont: NSFont,
        italicFont: NSFont,
        monoFont: NSFont,
        color: NSColor,
        accentColor: NSColor,
        paragraphStyle: NSParagraphStyle
    ) -> NSAttributedString {
        let linkCleaned = raw.replacingOccurrences(
            of: #"\[([^\]]+)\]\((https?://[^)]+)\)"#,
            with: "$1",
            options: .regularExpression
        )

        let result = NSMutableAttributedString()
        let pattern = #"(\*\*[^*]+\*\*|\*[^*]+\*|`[^`]+`)"#
        let baseAttrs: [NSAttributedString.Key: Any] = [
            .font: baseFont,
            .foregroundColor: color,
            .paragraphStyle: paragraphStyle
        ]

        guard let regex = try? NSRegularExpression(pattern: pattern) else {
            return NSAttributedString(string: linkCleaned, attributes: baseAttrs)
        }

        let nsRaw = linkCleaned as NSString
        let matches = regex.matches(in: linkCleaned, range: NSRange(location: 0, length: nsRaw.length))
        var cursor = 0

        for match in matches {
            if match.range.location > cursor {
                let plain = nsRaw.substring(with: NSRange(location: cursor, length: match.range.location - cursor))
                result.append(NSAttributedString(string: plain, attributes: baseAttrs))
            }

            let token = nsRaw.substring(with: match.range)
            if token.hasPrefix("**") && token.hasSuffix("**") && token.count > 4 {
                let inner = String(token.dropFirst(2).dropLast(2))
                var attrs = baseAttrs
                attrs[.font] = boldFont
                result.append(NSAttributedString(string: inner, attributes: attrs))
            } else if token.hasPrefix("*") && token.hasSuffix("*") && token.count > 2 {
                let inner = String(token.dropFirst().dropLast())
                var attrs = baseAttrs
                attrs[.font] = italicFont
                result.append(NSAttributedString(string: inner, attributes: attrs))
            } else if token.hasPrefix("`") && token.hasSuffix("`") && token.count > 2 {
                let inner = String(token.dropFirst().dropLast())
                var attrs = baseAttrs
                attrs[.font] = monoFont
                attrs[.foregroundColor] = accentColor
                attrs[.backgroundColor] = NSColor(calibratedWhite: 0.94, alpha: 1.0)
                result.append(NSAttributedString(string: inner, attributes: attrs))
            } else {
                result.append(NSAttributedString(string: token, attributes: baseAttrs))
            }
            cursor = match.range.location + match.range.length
        }

        if cursor < nsRaw.length {
            let tail = nsRaw.substring(from: cursor)
            result.append(NSAttributedString(string: tail, attributes: baseAttrs))
        }

        return result
    }

    private static func stripHTMLToMarkdownLikeText(_ html: String) -> String {
        var text = html
        text = text.replacingOccurrences(of: "<script[\\s\\S]*?</script>", with: "", options: .regularExpression)
        text = text.replacingOccurrences(of: "<style[\\s\\S]*?</style>", with: "", options: .regularExpression)
        text = text.replacingOccurrences(of: "<h1[^>]*>", with: "\n# ", options: .regularExpression)
        text = text.replacingOccurrences(of: "<h2[^>]*>", with: "\n## ", options: .regularExpression)
        text = text.replacingOccurrences(of: "<h3[^>]*>", with: "\n### ", options: .regularExpression)
        text = text.replacingOccurrences(of: "<li[^>]*>", with: "\n- ", options: .regularExpression)
        text = text.replacingOccurrences(of: "</(p|div|h1|h2|h3|li|tr)>", with: "\n", options: .regularExpression)
        text = text.replacingOccurrences(of: "<br\\s*/?>", with: "\n", options: .regularExpression)
        text = text.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
