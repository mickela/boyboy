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
    /// Generates a real, multi-page vector PDF natively on macOS using CoreText + CoreGraphics.
    /// Zero external dependencies, zero WebKit XPC overhead, works in both GUI and background/test contexts.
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

        let attributed = buildAttributedDocument(markdown: plainMarkdown, title: title)

        try FileManager.default.createDirectory(
            at: outputURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )

        // US Letter (612 x 792 pt) with 54 pt (0.75 in) margins
        var mediaBox = CGRect(x: 0, y: 0, width: 612, height: 792)
        let margin: CGFloat = 54
        let printableRect = CGRect(
            x: margin,
            y: margin,
            width: mediaBox.width - margin * 2,
            height: mediaBox.height - margin * 2
        )

        guard let pdfContext = CGContext(outputURL as CFURL, mediaBox: &mediaBox, nil) else {
            throw PDFGeneratorError.contextCreationFailed
        }

        let framesetter = CTFramesetterCreateWithAttributedString(attributed)
        var currentIndex: CFIndex = 0
        let totalLength = attributed.length
        var pagesRendered = 0

        while currentIndex < totalLength {
            pdfContext.beginPDFPage(nil)
            pdfContext.textMatrix = .identity

            let framePath = CGMutablePath()
            framePath.addRect(printableRect)

            let frame = CTFramesetterCreateFrame(
                framesetter,
                CFRange(location: currentIndex, length: 0),
                framePath,
                nil
            )
            CTFrameDraw(frame, pdfContext)

            let visibleRange = CTFrameGetVisibleStringRange(frame)
            pdfContext.endPDFPage()
            pagesRendered += 1

            if visibleRange.length <= 0 {
                break
            }
            currentIndex += visibleRange.length
        }

        // Handle empty document edge case
        if pagesRendered == 0 {
            pdfContext.beginPDFPage(nil)
            pdfContext.endPDFPage()
            pagesRendered = 1
        }

        pdfContext.closePDF()

        let verifiedPages = PDFDocument(url: outputURL)?.pageCount ?? pagesRendered
        let fileSize = (try? FileManager.default.attributesOfItem(atPath: outputURL.path)[.size] as? Int64) ?? 0
        return (verifiedPages, fileSize)
    }

    // MARK: - Attributed Document Builder

    private static func buildAttributedDocument(markdown: String, title: String?) -> NSAttributedString {
        let blocks = MarkdownBlockParser.parse(markdown)
        let result = NSMutableAttributedString()

        let bodyFont = NSFont(name: "AvenirNext-Regular", size: 11.5) ?? NSFont.systemFont(ofSize: 11.5)
        let boldFont = NSFont(name: "AvenirNext-DemiBold", size: 11.5) ?? NSFont.boldSystemFont(ofSize: 11.5)
        let italicFont = NSFont(name: "AvenirNext-Italic", size: 11.5) ?? NSFontManager.shared.convert(bodyFont, toHaveTrait: .italicFontMask)
        let monoFont = NSFont.monospacedSystemFont(ofSize: 10, weight: .regular)

        let bodyColor = NSColor(calibratedWhite: 0.12, alpha: 1.0)
        let headingColor = NSColor(calibratedWhite: 0.06, alpha: 1.0)
        let mutedColor = NSColor(calibratedWhite: 0.35, alpha: 1.0)

        if let title, !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let firstIsH1: Bool = {
                if case .heading(let level, _) = blocks.first, level == 1 { return true }
                return false
            }()
            if !firstIsH1 {
                let h1Font = NSFont(name: "AvenirNext-Bold", size: 21) ?? NSFont.boldSystemFont(ofSize: 21)
                let style = paragraphStyle(lineSpacing: 4, spaceBefore: 0, spaceAfter: 12)
                result.append(NSAttributedString(
                    string: title.trimmingCharacters(in: .whitespacesAndNewlines) + "\n",
                    attributes: [.font: h1Font, .foregroundColor: headingColor, .paragraphStyle: style]
                ))
            }
        }

        for (index, block) in blocks.enumerated() {
            switch block {
            case .heading(let level, let text):
                let size: CGFloat = switch level {
                case 1: 20
                case 2: 15
                case 3: 13
                default: 12
                }
                let font = NSFont(name: level == 1 ? "AvenirNext-Bold" : "AvenirNext-DemiBold", size: size)
                    ?? NSFont.boldSystemFont(ofSize: size)
                let style = paragraphStyle(
                    lineSpacing: 4,
                    spaceBefore: index == 0 ? 0 : (level <= 2 ? 12 : 8),
                    spaceAfter: 5
                )
                result.append(inlineAttributed(
                    text + "\n",
                    baseFont: font,
                    boldFont: font,
                    italicFont: italicFont,
                    monoFont: monoFont,
                    color: headingColor,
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
                    paragraphStyle: style
                ))

            case .bulletItem(let indent, let text):
                let left = CGFloat(indent) * 14 + 14
                let style = paragraphStyle(lineSpacing: 4.5, spaceBefore: 0, spaceAfter: 4, headIndent: left + 10, firstLineIndent: left)
                result.append(inlineAttributed(
                    "•  " + text + "\n",
                    baseFont: bodyFont,
                    boldFont: boldFont,
                    italicFont: italicFont,
                    monoFont: monoFont,
                    color: bodyColor,
                    paragraphStyle: style
                ))

            case .numberedItem(let indent, let number, let text):
                let left = CGFloat(indent) * 14 + 14
                let style = paragraphStyle(lineSpacing: 4.5, spaceBefore: 0, spaceAfter: 4, headIndent: left + 16, firstLineIndent: left)
                result.append(inlineAttributed(
                    "\(number).  " + text + "\n",
                    baseFont: bodyFont,
                    boldFont: boldFont,
                    italicFont: italicFont,
                    monoFont: monoFont,
                    color: bodyColor,
                    paragraphStyle: style
                ))

            case .blockquote(let text):
                let style = paragraphStyle(lineSpacing: 4.5, spaceBefore: 4, spaceAfter: 8, headIndent: 16, firstLineIndent: 16)
                result.append(inlineAttributed(
                    "“\(text)”\n",
                    baseFont: italicFont,
                    boldFont: boldFont,
                    italicFont: italicFont,
                    monoFont: monoFont,
                    color: mutedColor,
                    paragraphStyle: style
                ))

            case .divider:
                let style = paragraphStyle(lineSpacing: 2, spaceBefore: 6, spaceAfter: 8)
                result.append(NSAttributedString(
                    string: "────────────────────────────────────────────────────────\n",
                    attributes: [.font: monoFont, .foregroundColor: NSColor.lightGray, .paragraphStyle: style]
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
        paragraphStyle: NSParagraphStyle
    ) -> NSAttributedString {
        // Parse **bold**, *italic*, and `code` spans cleanly
        let result = NSMutableAttributedString()
        let pattern = #"(\*\*[^*]+\*\*|\*[^*]+\*|`[^`]+`)"#
        let baseAttrs: [NSAttributedString.Key: Any] = [
            .font: baseFont,
            .foregroundColor: color,
            .paragraphStyle: paragraphStyle
        ]

        guard let regex = try? NSRegularExpression(pattern: pattern) else {
            return NSAttributedString(string: raw, attributes: baseAttrs)
        }

        let nsRaw = raw as NSString
        let matches = regex.matches(in: raw, range: NSRange(location: 0, length: nsRaw.length))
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
