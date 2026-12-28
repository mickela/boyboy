import AppKit
import SwiftUI

public enum CodeSyntaxHighlighter {
    private static let commonKeywords: Set<String> = [
        // Swift / C-like / JS / TS / Rust / Go / Python / SQL
        "func", "let", "var", "struct", "class", "enum", "protocol", "extension",
        "import", "return", "if", "else", "guard", "switch", "case", "default",
        "for", "while", "in", "break", "continue", "do", "try", "catch", "throw",
        "throws", "async", "await", "actor", "public", "private", "internal", "fileprivate",
        "static", "final", "override", "init", "self", "Self", "nil", "true", "false",
        "def", "from", "as", "with", "yield", "lambda", "None", "True", "False", "pass",
        "const", "function", "export", "interface", "type", "new", "typeof", "undefined", "null",
        "fn", "pub", "mut", "impl", "match", "use", "mod", "crate", "package", "go", "defer",
        "SELECT", "FROM", "WHERE", "INSERT", "INTO", "UPDATE", "DELETE", "CREATE", "TABLE",
        "JOIN", "ON", "GROUP", "BY", "ORDER", "LIMIT", "AND", "OR", "NOT", "AS", "NULL",
        "select", "from", "where", "insert", "into", "update", "delete", "create", "table"
    ]

    public static func highlight(code: String, language: String) -> AttributedString {
        let lang = language.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let nsString = code as NSString
        let fullRange = NSRange(location: 0, length: nsString.length)

        let mutable = NSMutableAttributedString(
            string: code,
            attributes: [
                .foregroundColor: NSColor.labelColor
            ]
        )

        // 1. Types (PascalCase identifiers)
        applyRegex(#"\b[A-Z][A-Za-z0-9_]*\b"#, color: .systemTeal, to: mutable, in: code, range: fullRange)

        // 2. Numbers
        applyRegex(#"\b\d+(\.\d+)?\b"#, color: .systemOrange, to: mutable, in: code, range: fullRange)

        // 3. Keywords (word-boundary matches)
        if let regex = try? NSRegularExpression(pattern: #"\b[A-Za-z_][A-Za-z0-9_]*\b"#) {
            for match in regex.matches(in: code, range: fullRange) {
                let word = nsString.substring(with: match.range)
                if commonKeywords.contains(word) {
                    mutable.addAttribute(.foregroundColor, value: NSColor.systemPink, range: match.range)
                }
            }
        }

        // 4. JSON keys ("key":)
        if lang == "json" {
            applyRegex(#""[^"\\]*(?:\\.[^"\\]*)*"\s*(?=:)"#, color: .systemBlue, to: mutable, in: code, range: fullRange)
        }

        // 5. Strings (double and single quoted)
        applyRegex(#""[^"\\\n]*(?:\\.[^"\\\n]*)*""#, color: .systemGreen, to: mutable, in: code, range: fullRange)
        applyRegex(#"'[^'\\\n]*(?:\\.[^'\\\n]*)*'"#, color: .systemGreen, to: mutable, in: code, range: fullRange)

        // 6. Attributes / decorators (@Observable, @MainActor, etc.)
        applyRegex(#"@[A-Za-z_][A-Za-z0-9_]*"#, color: .systemPurple, to: mutable, in: code, range: fullRange)

        // 7. Comments (always last so they win over keywords/strings inside comments)
        applyRegex(#"//[^\n]*"#, color: .secondaryLabelColor, to: mutable, in: code, range: fullRange)
        applyRegex(#"/\*[\s\S]*?\*/"#, color: .secondaryLabelColor, to: mutable, in: code, range: fullRange)
        if ["py", "python", "sh", "bash", "zsh", "yaml", "yml", "toml", "rb", "ruby", ""].contains(lang) {
            applyRegex(#"#[^\n]*"#, color: .secondaryLabelColor, to: mutable, in: code, range: fullRange)
        }

        return AttributedString(mutable)
    }

    private static func applyRegex(
        _ pattern: String,
        color: NSColor,
        to target: NSMutableAttributedString,
        in source: String,
        range: NSRange
    ) {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return }
        for match in regex.matches(in: source, range: range) {
            target.addAttribute(.foregroundColor, value: color, range: match.range)
        }
    }
}
