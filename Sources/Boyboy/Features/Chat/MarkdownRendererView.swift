import AppKit
import SwiftUI

public struct MarkdownRendererView: View {
    @Environment(AppState.self) private var appState
    public let content: String

    public init(content: String) {
        self.content = content
    }

    public var body: some View {
        let blocks = MarkdownBlockParser.parse(content)
        let baseSize = CGFloat(appState.chatFontSize)
        let lineSpacing = CGFloat(appState.chatLineSpacing)
        let fontFamily = appState.chatFontFamily

        VStack(alignment: .leading, spacing: 11) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { index, block in
                switch block {
                case .heading(let level, let text):
                    inlineMarkdownText(text)
                        .font(headingFont(level: level, baseSize: baseSize, family: fontFamily))
                        .lineSpacing(max(4, lineSpacing - 1))
                        .padding(.top, index == 0 ? 0 : (level <= 2 ? 10 : 6))
                        .padding(.bottom, 2)
                        .frame(maxWidth: .infinity, alignment: .leading)

                case .paragraph(let text):
                    inlineMarkdownText(text)
                        .font(fontFamily.font(size: baseSize))
                        .lineSpacing(lineSpacing)
                        .frame(maxWidth: .infinity, alignment: .leading)

                case .bulletItem(let indent, let text):
                    HStack(alignment: .firstTextBaseline, spacing: 9) {
                        Text("•")
                            .font(fontFamily.font(size: baseSize, weight: .bold))
                            .foregroundStyle(.secondary)
                        inlineMarkdownText(text)
                            .font(fontFamily.font(size: baseSize))
                            .lineSpacing(lineSpacing)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.leading, CGFloat(indent) * 16 + 4)

                case .numberedItem(let indent, let number, let text):
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("\(number).")
                            .font(fontFamily.font(size: baseSize, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                        inlineMarkdownText(text)
                            .font(fontFamily.font(size: baseSize))
                            .lineSpacing(lineSpacing)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.leading, CGFloat(indent) * 16 + 4)

                case .blockquote(let text):
                    HStack(alignment: .top, spacing: 12) {
                        RoundedRectangle(cornerRadius: 2)
                            .fill(Color.accentColor.opacity(0.6))
                            .frame(width: 3)
                        inlineMarkdownText(text)
                            .font(fontFamily.font(size: baseSize))
                            .foregroundStyle(.secondary)
                            .lineSpacing(lineSpacing)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.vertical, 4)

                case .divider:
                    Divider()
                        .opacity(0.5)
                        .padding(.vertical, 6)

                case .code(let language, let code):
                    CodeBlockView(language: language, code: code)
                        .padding(.vertical, 2)
                }
            }
        }
        .textSelection(.enabled)
    }

    private func headingFont(level: Int, baseSize: CGFloat, family: ChatFontFamily) -> Font {
        switch level {
        case 1: return family.font(size: baseSize + 7, weight: .bold)
        case 2: return family.font(size: baseSize + 4, weight: .semibold)
        case 3: return family.font(size: baseSize + 2, weight: .semibold)
        default: return family.font(size: baseSize + 1, weight: .semibold)
        }
    }

    private func inlineMarkdownText(_ raw: String) -> Text {
        if let attributed = try? AttributedString(
            markdown: raw,
            options: AttributedString.MarkdownParsingOptions(
                interpretedSyntax: .inlineOnlyPreservingWhitespace
            )
        ) {
            return Text(attributed)
        }
        return Text(raw)
    }
}

// MARK: - Block-Level Markdown Parser

public enum MarkdownBlock: Equatable, Sendable {
    case heading(level: Int, text: String)
    case paragraph(String)
    case bulletItem(indent: Int, text: String)
    case numberedItem(indent: Int, number: String, text: String)
    case blockquote(String)
    case divider
    case code(language: String, code: String)
}

public enum MarkdownBlockParser {
    public static func parse(_ raw: String) -> [MarkdownBlock] {
        var blocks: [MarkdownBlock] = []
        let lines = raw.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")

        var inCode = false
        var codeLanguage = ""
        var codeLines: [String] = []
        var paragraphLines: [String] = []

        func flushParagraph() {
            let joined = paragraphLines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            if !joined.isEmpty {
                blocks.append(.paragraph(joined))
            }
            paragraphLines = []
        }

        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            // Fenced code blocks
            if trimmed.hasPrefix("```") {
                if inCode {
                    blocks.append(.code(language: codeLanguage, code: codeLines.joined(separator: "\n")))
                    codeLines = []
                    codeLanguage = ""
                    inCode = false
                } else {
                    flushParagraph()
                    codeLanguage = String(trimmed.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                    inCode = true
                }
                continue
            }

            if inCode {
                codeLines.append(line)
                continue
            }

            // Blank line separates paragraphs
            if trimmed.isEmpty {
                flushParagraph()
                continue
            }

            // Horizontal rule (---, ***, ___)
            if trimmed == "---" || trimmed == "***" || trimmed == "___" {
                flushParagraph()
                blocks.append(.divider)
                continue
            }

            // Headings (# through ######)
            if let heading = parseHeading(trimmed) {
                flushParagraph()
                blocks.append(.heading(level: heading.level, text: heading.text))
                continue
            }

            // Blockquote (> ...)
            if trimmed.hasPrefix(">") {
                flushParagraph()
                var content = String(trimmed.dropFirst())
                if content.hasPrefix(" ") { content.removeFirst() }
                blocks.append(.blockquote(content))
                continue
            }

            // Unordered list (- , * , + )
            if let bullet = parseBullet(line) {
                flushParagraph()
                blocks.append(.bulletItem(indent: bullet.indent, text: bullet.text))
                continue
            }

            // Ordered list (1. , 2. )
            if let numbered = parseNumbered(line) {
                flushParagraph()
                blocks.append(.numberedItem(indent: numbered.indent, number: numbered.number, text: numbered.text))
                continue
            }

            paragraphLines.append(line)
        }

        if inCode {
            blocks.append(.code(language: codeLanguage, code: codeLines.joined(separator: "\n")))
        } else {
            flushParagraph()
        }

        return blocks
    }

    private static func parseHeading(_ trimmed: String) -> (level: Int, text: String)? {
        var level = 0
        for ch in trimmed {
            if ch == "#" {
                level += 1
            } else {
                break
            }
        }
        guard (1...6).contains(level) else { return nil }
        let afterHashes = trimmed.dropFirst(level)
        guard afterHashes.first == " " else { return nil }
        let text = afterHashes.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return nil }
        return (level, text)
    }

    private static func parseBullet(_ line: String) -> (indent: Int, text: String)? {
        let leadingSpaces = line.prefix(while: { $0 == " " || $0 == "\t" })
        let indent = leadingSpaces.reduce(0) { $0 + ($1 == "\t" ? 1 : 0) } + (leadingSpaces.filter { $0 == " " }.count / 2)
        let rest = line.dropFirst(leadingSpaces.count)
        guard rest.hasPrefix("- ") || rest.hasPrefix("* ") || rest.hasPrefix("+ ") else {
            return nil
        }
        let text = String(rest.dropFirst(2)).trimmingCharacters(in: .whitespaces)
        return (indent, text)
    }

    private static func parseNumbered(_ line: String) -> (indent: Int, number: String, text: String)? {
        let leadingSpaces = line.prefix(while: { $0 == " " || $0 == "\t" })
        let indent = leadingSpaces.reduce(0) { $0 + ($1 == "\t" ? 1 : 0) } + (leadingSpaces.filter { $0 == " " }.count / 2)
        let rest = line.dropFirst(leadingSpaces.count)
        let digits = rest.prefix(while: { $0.isNumber })
        guard !digits.isEmpty else { return nil }
        let afterDigits = rest.dropFirst(digits.count)
        guard afterDigits.hasPrefix(". ") else { return nil }
        let text = String(afterDigits.dropFirst(2)).trimmingCharacters(in: .whitespaces)
        return (indent, String(digits), text)
    }
}

// MARK: - Code Block View

private struct CodeBlockView: View {
    let language: String
    let code: String
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(language.isEmpty ? "code" : language)
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(code, forType: .string)
                    copied = true
                    Task {
                        try? await Task.sleep(for: .seconds(1.5))
                        copied = false
                    }
                } label: {
                    Label(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc")
                        .font(.system(size: 11, weight: .medium))
                }
                .buttonStyle(.plain)
                .foregroundStyle(copied ? .green : .secondary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(Color.primary.opacity(0.06))

            ScrollView(.horizontal, showsIndicators: true) {
                Text(CodeSyntaxHighlighter.highlight(code: code, language: language))
                    .font(.system(size: 12.5, design: .monospaced))
                    .lineSpacing(5)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .background(Color.primary.opacity(0.04))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(Color.primary.opacity(0.1), lineWidth: 1)
        )
    }
}
