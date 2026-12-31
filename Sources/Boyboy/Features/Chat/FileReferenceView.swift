import AppKit
import SwiftUI

public enum LocalFilePathExtractor {
    /// Extracts existing local macOS file paths mentioned in a message (supports /Users/..., /tmp/..., ~/...).
    public static func extractExistingFiles(from text: String) -> [URL] {
        guard !text.isEmpty else { return [] }
        let fm = FileManager.default
        var seen: Set<String> = []
        var found: [URL] = []

        // Match absolute (/Users/..., /tmp/..., /var/..., /Applications/...) or tilde (~/...) file paths
        // Handles both unquoted paths and quoted/backticked paths that may contain spaces.
        let patterns = [
            #"[`"']((?:/(?:Users|tmp|private/tmp|var|Volumes|Applications)|~)/[^`"'\n]+?\.[A-Za-z0-9]{1,8})[`"']"#,
            #"((?:/(?:Users|tmp|private/tmp|var|Volumes|Applications)|~)/[^\s`"'\)\],;<>]+?\.[A-Za-z0-9]{1,8})"#
        ]

        let nsText = text as NSString
        let fullRange = NSRange(location: 0, length: nsText.length)

        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern) else { continue }
            for match in regex.matches(in: text, range: fullRange) {
                guard match.numberOfRanges >= 2 else { continue }
                let candidate = nsText.substring(with: match.range(at: 1))
                    .trimmingCharacters(in: CharacterSet(charactersIn: ".,:;!?)\"'`"))
                guard !candidate.isEmpty else { continue }

                let expanded = (candidate as NSString).expandingTildeInPath
                let url = URL(fileURLWithPath: expanded).standardizedFileURL
                guard !seen.contains(url.path) else { continue }

                var isDir: ObjCBool = false
                if fm.fileExists(atPath: url.path, isDirectory: &isDir), !isDir.boolValue {
                    seen.insert(url.path)
                    found.append(url)
                }
            }
        }

        return found
    }
}

public struct DetectedFileCardsView: View {
    public let files: [URL]

    public init(files: [URL]) {
        self.files = files
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(files, id: \.path) { url in
                HStack(spacing: 10) {
                    Image(systemName: iconName(for: url))
                        .font(.system(size: 16))
                        .foregroundStyle(iconColor(for: url))
                        .frame(width: 24)

                    VStack(alignment: .leading, spacing: 1) {
                        Text(url.lastPathComponent)
                            .font(.system(size: 12.5, weight: .semibold))
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Text(compactDirectory(for: url))
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }

                    Spacer(minLength: 8)

                    Button {
                        NSWorkspace.shared.open(url)
                    } label: {
                        Label("Open", systemImage: "arrow.up.forward.app")
                            .font(.system(size: 11.5, weight: .medium))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .help("Open \(url.lastPathComponent)")

                    Button {
                        NSWorkspace.shared.activateFileViewerSelecting([url])
                    } label: {
                        Label("Show in Finder", systemImage: "folder")
                            .font(.system(size: 11.5, weight: .medium))
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .help("Reveal \(url.lastPathComponent) in Finder")
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(Color.primary.opacity(0.10), lineWidth: 1)
                )
            }
        }
    }

    private func compactDirectory(for url: URL) -> String {
        let dir = url.deletingLastPathComponent().path
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        if dir.hasPrefix(home) {
            return "~" + dir.dropFirst(home.count)
        }
        return dir
    }

    private func iconName(for url: URL) -> String {
        switch url.pathExtension.lowercased() {
        case "pdf": return "doc.richtext.fill"
        case "docx", "doc": return "doc.text.fill"
        case "xlsx", "xls", "csv": return "tablecells.fill"
        case "pptx", "ppt", "key": return "rectangle.on.rectangle.angled"
        case "png", "jpg", "jpeg", "webp", "gif", "heic": return "photo.fill"
        case "zip", "tar", "gz": return "doc.zipper"
        case "html", "htm": return "globe"
        case "swift", "py", "js", "ts", "json": return "chevron.left.forwardslash.chevron.right"
        default: return "doc.fill"
        }
    }

    private func iconColor(for url: URL) -> Color {
        switch url.pathExtension.lowercased() {
        case "pdf": return .red
        case "docx", "doc": return .blue
        case "xlsx", "xls", "csv": return .green
        case "pptx", "ppt", "key": return .orange
        case "png", "jpg", "jpeg", "webp", "gif": return .purple
        default: return .accentColor
        }
    }
}
