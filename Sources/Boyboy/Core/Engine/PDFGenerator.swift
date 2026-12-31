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
    /// Includes a styled cover/header banner on page 1, section dividers, formatted Markdown tables,
    /// clean link rendering, and running page numbers ("Page X of Y").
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

        // Extract effective title (from explicit param or first H1) so we render it in the styled header banner
        let (bannerTitle, bodyMarkdown) = extractTitleAndBody(markdown: plainMarkdown, explicitTitle: title)
        let attributed = buildAttributedDocument(markdown: bodyMarkdown, title: nil)

        try FileManager.default.createDirectory(
            at: outputURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )

        // US Letter (612 x 792 pt)
        var mediaBox = CGRect(x: 0, y: 0, width: 612, height: 792)
        let marginX: CGFloat = 52
        let marginBottom: CGFloat = 56
        let marginTopNormal: CGFloat = 56
        let headerBandHeight: CGFloat = 94
        let page1TopY: CGFloat = mediaBox.height - headerBandHeight - 24

        // First pass: calculate page ranges so we know totalPages for "Page X of Y" footers
        let framesetter = CTFramesetterCreateWithAttributedString(attributed)
        var pageRanges: [CFRange] = []
        var cursor: CFIndex = 0
        let totalLength = attributed.length

        while cursor < totalLength {
            let isFirst = pageRanges.isEmpty
            let contentTop = isFirst ? page1TopY : (mediaBox.height - marginTopNormal)
            let rect = CGRect(
                x: marginX,
                y: marginBottom,
                width: mediaBox.width - marginX * 2,
                height: max(100, contentTop - marginBottom)
            )
            let path = CGMutablePath()
            path.addRect(rect)
            let frame = CTFramesetterCreateFrame(framesetter, CFRange(location: cursor, length: 0), path, nil)
            let visible = CTFrameGetVisibleStringRange(frame)
            if visible.length <= 0 { break }
            pageRanges.append(visible)
            cursor += visible.length
        }

        if pageRanges.isEmpty {
            pageRanges.append(CFRange(location: 0, length: 0))
        }

        guard let pdfContext = CGContext(outputURL as CFURL, mediaBox: &mediaBox, nil) else {
            throw PDFGeneratorError.contextCreationFailed
        }

        let totalPages = pageRanges.count
        let dateString = Date.now.formatted(date: .long, time: .omitted)

        for (pageIndex, range) in pageRanges.enumerated() {
            pdfContext.beginPDFPage(nil)
            pdfContext.textMatrix = .identity

            let isFirst = (pageIndex == 0)

            // Draw page 1 editorial header banner
            if isFirst {
                drawHeaderBanner(
                    in: pdfContext,
                    pageWidth: mediaBox.width,
                    pageHeight: mediaBox.height,
                    bandHeight: headerBandHeight,
                    marginX: marginX,
                    title: bannerTitle,
                    subtitle: dateString
                )
            } else {
                // Subtle top accent bar on continuation pages
                pdfContext.setFillColor(CGColor(red: 0.11, green: 0.15, blue: 0.22, alpha: 1.0))
                pdfContext.fill(CGRect(x: 0, y: mediaBox.height - 6, width: mediaBox.width, height: 6))
            }

            // Draw page body text
            if range.length > 0 {
                let contentTop = isFirst ? page1TopY : (mediaBox.height - marginTopNormal)
                let rect = CGRect(
                    x: marginX,
                    y: marginBottom,
                    width: mediaBox.width - marginX * 2,
                    height: max(100, contentTop - marginBottom)
                )
                let path = CGMutablePath()
                path.addRect(rect)
                let frame = CTFramesetterCreateFrame(framesetter, range, path, nil)
                CTFrameDraw(frame, pdfContext)
            }

            // Draw clean footer with hairline & "Page X of Y"
            drawFooter(
                in: pdfContext,
                pageWidth: mediaBox.width,
                marginX: marginX,
                title: bannerTitle,
                pageNumber: pageIndex + 1,
                totalPages: totalPages
            )

            pdfContext.endPDFPage()
        }

        pdfContext.closePDF()

        let verifiedPages = PDFDocument(url: outputURL)?.pageCount ?? totalPages
        let fileSize = (try? FileManager.default.attributesOfItem(atPath: outputURL.path)[.size] as? Int64) ?? 0
        return (verifiedPages, fileSize)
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
        // Rich dark slate background
        ctx.setFillColor(CGColor(red: 0.10, green: 0.13, blue: 0.19, alpha: 1.0))
        ctx.fill(bannerRect)

        // Subtle emerald/sage accent stripe at bottom of banner
        ctx.setFillColor(CGColor(red: 0.36, green: 0.56, blue: 0.49, alpha: 1.0))
        ctx.fill(CGRect(x: 0, y: pageHeight - bandHeight, width: pageWidth, height: 3.5))

        // Title text
        let titleFont = NSFont(name: "AvenirNext-Bold", size: 20) ?? NSFont.boldSystemFont(ofSize: 20)
        let titleAttr = NSAttributedString(
            string: title,
            attributes: [
                .font: titleFont,
                .foregroundColor: NSColor.white
            ]
        )
        let titleRect = CGRect(x: marginX, y: pageHeight - bandHeight + 30, width: pageWidth - marginX * 2, height: 42)
        drawSingleFrame(titleAttr, in: titleRect, context: ctx)

        // Subtitle / date
        let subFont = NSFont(name: "AvenirNext-Medium", size: 9.5) ?? NSFont.systemFont(ofSize: 9.5)
        let subAttr = NSAttributedString(
            string: subtitle.uppercased(),
            attributes: [
                .font: subFont,
                .foregroundColor: NSColor(calibratedWhite: 0.78, alpha: 1.0)
            ]
        )
        let subRect = CGRect(x: marginX, y: pageHeight - bandHeight + 12, width: pageWidth - marginX * 2, height: 18)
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
        // Subtle hairline
        ctx.setStrokeColor(CGColor(gray: 0.85, alpha: 1.0))
        ctx.setLineWidth(0.75)
        ctx.move(to: CGPoint(x: marginX, y: 40))
        ctx.addLine(to: CGPoint(x: pageWidth - marginX, y: 40))
        ctx.strokePath()

        let footerFont = NSFont(name: "AvenirNext-Regular", size: 8.5) ?? NSFont.systemFont(ofSize: 8.5)
        let footerColor = NSColor(calibratedWhite: 0.48, alpha: 1.0)

        let leftAttr = NSAttributedString(
            string: String(title.prefix(64)),
            attributes: [.font: footerFont, .foregroundColor: footerColor]
        )
        drawSingleFrame(leftAttr, in: CGRect(x: marginX, y: 18, width: 320, height: 16), context: ctx)

        let rightStyle = NSMutableParagraphStyle()
        rightStyle.alignment = .right
        let rightAttr = NSAttributedString(
            string: "Page \(pageNumber) of \(totalPages)",
            attributes: [.font: footerFont, .foregroundColor: footerColor, .paragraphStyle: rightStyle]
        )
        drawSingleFrame(rightAttr, in: CGRect(x: pageWidth - marginX - 120, y: 18, width: 120, height: 16), context: ctx)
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

    // MARK: - Attributed Document Builder (Shared by PDF & DOCX)

    public static func buildAttributedDocument(markdown: String, title: String?) -> NSAttributedString {
        // Pre-normalize escaped literal "\n" sequences if a model accidentally emitted them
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
                let size: CGFloat = switch level {
                case 1: 18
                case 2: 14
                case 3: 12
                default: 11.5
                }
                let font = NSFont(name: level <= 2 ? "AvenirNext-Bold" : "AvenirNext-DemiBold", size: size)
                    ?? NSFont.boldSystemFont(ofSize: size)
                let style = paragraphStyle(
                    lineSpacing: 3.5,
                    spaceBefore: index == 0 ? 2 : (level <= 2 ? 15 : 10),
                    spaceAfter: 5
                )
                let prefix = level == 2 ? "▪  " : ""
                if !prefix.isEmpty {
                    result.append(NSAttributedString(
                        string: prefix,
                        attributes: [.font: font, .foregroundColor: accentColor, .paragraphStyle: style]
                    ))
                }
                result.append(inlineAttributed(
                    text + "\n",
                    baseFont: font,
                    boldFont: font,
                    italicFont: italicFont,
                    monoFont: monoFont,
                    color: headingColor,
                    accentColor: accentColor,
                    paragraphStyle: style
                ))

            case .paragraph(let text):
                let style = paragraphStyle(lineSpacing: 5, spaceBefore: 0, spaceAfter: 8)
                result.append(inlineAttributed(
                    text + "\n",
                    baseFont: bodyFont,
                    boldFont: boldFont,
                    italicFont: italicFont,
                    monoFont: monoFont,
                    color: bodyColor,
                    accentColor: accentColor,
                    paragraphStyle: style
                ))

            case .bulletItem(let indent, let text):
                let left = CGFloat(indent) * 14 + 12
                let style = paragraphStyle(lineSpacing: 4.5, spaceBefore: 0, spaceAfter: 4.5, headIndent: left + 12, firstLineIndent: left)
                result.append(NSAttributedString(
                    string: "•  ",
                    attributes: [.font: boldFont, .foregroundColor: accentColor, .paragraphStyle: style]
                ))
                result.append(inlineAttributed(
                    text + "\n",
                    baseFont: bodyFont,
                    boldFont: boldFont,
                    italicFont: italicFont,
                    monoFont: monoFont,
                    color: bodyColor,
                    accentColor: accentColor,
                    paragraphStyle: style
                ))

            case .numberedItem(let indent, let number, let text):
                let left = CGFloat(indent) * 14 + 12
                let style = paragraphStyle(lineSpacing: 4.5, spaceBefore: 0, spaceAfter: 4.5, headIndent: left + 18, firstLineIndent: left)
                result.append(NSAttributedString(
                    string: "\(number).  ",
                    attributes: [.font: boldFont, .foregroundColor: accentColor, .paragraphStyle: style]
                ))
                result.append(inlineAttributed(
                    text + "\n",
                    baseFont: bodyFont,
                    boldFont: boldFont,
                    italicFont: italicFont,
                    monoFont: monoFont,
                    color: bodyColor,
                    accentColor: accentColor,
                    paragraphStyle: style
                ))

            case .blockquote(let text):
                let style = paragraphStyle(lineSpacing: 4.5, spaceBefore: 4, spaceAfter: 8, headIndent: 16, firstLineIndent: 16)
                result.append(inlineAttributed(
                    "│  \(text)\n",
                    baseFont: italicFont,
                    boldFont: boldFont,
                    italicFont: italicFont,
                    monoFont: monoFont,
                    color: mutedColor,
                    accentColor: accentColor,
                    paragraphStyle: style
                ))

            case .table(let headers, let rows):
                appendTable(
                    headers: headers,
                    rows: rows,
                    to: result,
                    bodyFont: bodyFont,
                    boldFont: boldFont,
                    headingColor: headingColor,
                    bodyColor: bodyColor
                )

            case .divider:
                let style = paragraphStyle(lineSpacing: 2, spaceBefore: 6, spaceAfter: 8)
                result.append(NSAttributedString(
                    string: "────────────────────────────────────────────────────────────\n",
                    attributes: [.font: monoFont, .foregroundColor: NSColor(calibratedWhite: 0.80, alpha: 1.0), .paragraphStyle: style]
                ))

            case .code(_, let code):
                let style = paragraphStyle(lineSpacing: 3, spaceBefore: 4, spaceAfter: 8, headIndent: 10, firstLineIndent: 10)
                result.append(NSAttributedString(
                    string: code + "\n",
                    attributes: [
                        .font: monoFont,
                        .foregroundColor: bodyColor,
                        .backgroundColor: NSColor(calibratedWhite: 0.95, alpha: 1.0),
                        .paragraphStyle: style
                    ]
                ))
            }
        }

        return result
    }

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

        while i < lines.count {
            let line = lines[i].trimmingCharacters(in: .whitespaces)
            // Detect Markdown table: line with | followed by separator line |---|
            if line.contains("|"),
               i + 1 < lines.count,
               isTableSeparator(lines[i + 1].trimmingCharacters(in: .whitespaces)) {
                flushBuffer()
                let headers = splitTableRow(line)
                i += 2
                var rows: [[String]] = []
                while i < lines.count {
                    let rowLine = lines[i].trimmingCharacters(in: .whitespaces)
                    guard rowLine.contains("|") && !rowLine.isEmpty else { break }
                    rows.append(splitTableRow(rowLine))
                    i += 1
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

    private static func appendTable(
        headers: [String],
        rows: [[String]],
        to result: NSMutableAttributedString,
        bodyFont: NSFont,
        boldFont: NSFont,
        headingColor: NSColor,
        bodyColor: NSColor
    ) {
        let colCount = max(headers.count, rows.map(\.count).max() ?? 1)
        let usableWidth: CGFloat = 500
        let colWidth = usableWidth / CGFloat(max(1, colCount))

        let tabStops = (1..<colCount).map { idx in
            NSTextTab(textAlignment: .left, location: CGFloat(idx) * colWidth, options: [:])
        }

        let headerStyle = NSMutableParagraphStyle()
        headerStyle.tabStops = tabStops
        headerStyle.paragraphSpacingBefore = 8
        headerStyle.paragraphSpacing = 5
        headerStyle.lineSpacing = 3

        let headerText = headers.joined(separator: "\t") + "\n"
        result.append(NSAttributedString(
            string: headerText,
            attributes: [
                .font: boldFont,
                .foregroundColor: headingColor,
                .backgroundColor: NSColor(calibratedWhite: 0.93, alpha: 1.0),
                .paragraphStyle: headerStyle
            ]
        ))

        for (rIdx, row) in rows.enumerated() {
            let rowStyle = NSMutableParagraphStyle()
            rowStyle.tabStops = tabStops
            rowStyle.paragraphSpacing = (rIdx == rows.count - 1) ? 10 : 4
            rowStyle.lineSpacing = 3
            var attrs: [NSAttributedString.Key: Any] = [
                .font: bodyFont,
                .foregroundColor: bodyColor,
                .paragraphStyle: rowStyle
            ]
            if rIdx % 2 == 1 {
                attrs[.backgroundColor] = NSColor(calibratedWhite: 0.97, alpha: 1.0)
            }
            result.append(NSAttributedString(
                string: row.joined(separator: "\t") + "\n",
                attributes: attrs
            ))
        }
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
        // Convert Markdown links [Label](url) -> Label before inline styling so raw brackets never leak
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
