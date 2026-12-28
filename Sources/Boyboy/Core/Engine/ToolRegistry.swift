import Foundation

public struct BoyboyToolDescriptor: Identifiable, Sendable, Equatable {
    public var id: String { name }
    public let name: String
    public let displayName: String
    public let iconName: String
    public let summary: String
    public let requiresApproval: Bool
    public let definition: OllamaToolDefinition
}

public struct ToolExecutionContext: Sendable {
    public let projectFolderPath: String?

    public init(projectFolderPath: String?) {
        self.projectFolderPath = projectFolderPath
    }
}

public struct PendingToolApproval: Identifiable, Sendable {
    public let id: UUID
    public let conversationID: UUID
    public let toolCall: OllamaToolCall
    public let description: String

    public init(
        id: UUID = UUID(),
        conversationID: UUID,
        toolCall: OllamaToolCall,
        description: String
    ) {
        self.id = id
        self.conversationID = conversationID
        self.toolCall = toolCall
        self.description = description
    }
}

public enum ToolRegistry {
    public static let allTools: [BoyboyToolDescriptor] = [
        BoyboyToolDescriptor(
            name: "list_project_files",
            displayName: "List Project Files",
            iconName: "folder",
            summary: "Lists files inside the project's linked folder.",
            requiresApproval: false,
            definition: OllamaToolDefinition(
                function: .init(
                    name: "list_project_files",
                    description: "List files in the current project's linked folder or a relative subdirectory.",
                    parameters: .init(
                        properties: [
                            "subpath": .init(type: "string", description: "Optional relative subdirectory path inside the project folder.")
                        ],
                        required: []
                    )
                )
            )
        ),
        BoyboyToolDescriptor(
            name: "read_file",
            displayName: "Read Project File",
            iconName: "doc.text",
            summary: "Reads a text, Markdown, code, or PDF file inside the project folder.",
            requiresApproval: false,
            definition: OllamaToolDefinition(
                function: .init(
                    name: "read_file",
                    description: "Read the contents of a file inside the current project's linked folder.",
                    parameters: .init(
                        properties: [
                            "path": .init(type: "string", description: "Relative file path inside the project folder.")
                        ],
                        required: ["path"]
                    )
                )
            )
        ),
        BoyboyToolDescriptor(
            name: "search_files",
            displayName: "Search Project Files",
            iconName: "magnifyingglass",
            summary: "Searches for a text query across files in the project folder.",
            requiresApproval: false,
            definition: OllamaToolDefinition(
                function: .init(
                    name: "search_files",
                    description: "Search for a case-insensitive text substring across files in the current project folder.",
                    parameters: .init(
                        properties: [
                            "query": .init(type: "string", description: "Text substring to search for.")
                        ],
                        required: ["query"]
                    )
                )
            )
        ),
        BoyboyToolDescriptor(
            name: "web_search",
            displayName: "Web Search",
            iconName: "magnifyingglass.circle",
            summary: "Searches the web and returns titles, URLs, and snippets for up-to-date facts.",
            requiresApproval: false,
            definition: OllamaToolDefinition(
                function: .init(
                    name: "web_search",
                    description: "Search the live web for current events, facts, documentation, people, companies, or anything you are not certain about. Returns titles, URLs, and snippets.",
                    parameters: .init(
                        properties: [
                            "query": .init(type: "string", description: "The search query to look up on the web.")
                        ],
                        required: ["query"]
                    )
                )
            )
        ),
        BoyboyToolDescriptor(
            name: "fetch_url",
            displayName: "Fetch Web URL",
            iconName: "globe",
            summary: "Fetches readable text from an HTTP or HTTPS URL.",
            requiresApproval: false,
            definition: OllamaToolDefinition(
                function: .init(
                    name: "fetch_url",
                    description: "Fetch the text content of a web page or API endpoint via HTTP GET.",
                    parameters: .init(
                        properties: [
                            "url": .init(type: "string", description: "The full http:// or https:// URL to fetch.")
                        ],
                        required: ["url"]
                    )
                )
            )
        ),
        BoyboyToolDescriptor(
            name: "run_shell",
            displayName: "Run Shell Command",
            iconName: "terminal",
            summary: "Runs a zsh command in the project folder (asks for your approval first).",
            requiresApproval: true,
            definition: OllamaToolDefinition(
                function: .init(
                    name: "run_shell",
                    description: "Run a shell command in zsh inside the project directory. Requires user approval before execution.",
                    parameters: .init(
                        properties: [
                            "command": .init(type: "string", description: "The zsh command line to run.")
                        ],
                        required: ["command"]
                    )
                )
            )
        )
    ]

    public static func descriptor(named name: String) -> BoyboyToolDescriptor? {
        allTools.first { $0.name == name }
    }

    public static func definitions(for enabledNames: Set<String>) -> [OllamaToolDefinition] {
        allTools
            .filter { enabledNames.contains($0.name) }
            .map(\.definition)
    }

    public static func execute(
        call: OllamaToolCall,
        context: ToolExecutionContext
    ) async -> String {
        let name = call.function.name
        let args = call.function.arguments

        switch name {
        case "list_project_files":
            return executeListFiles(subpath: args["subpath"]?.stringValue, context: context)
        case "read_file":
            return executeReadFile(relativePath: args["path"]?.stringValue ?? "", context: context)
        case "search_files":
            return executeSearchFiles(query: args["query"]?.stringValue ?? "", context: context)
        case "web_search":
            return await executeWebSearch(query: args["query"]?.stringValue ?? "")
        case "fetch_url":
            return await executeFetchURL(urlString: args["url"]?.stringValue ?? "")
        case "run_shell":
            return await executeShell(command: args["command"]?.stringValue ?? "", context: context)
        default:
            return "Error: Unknown tool '\(name)'."
        }
    }

    // MARK: - Tool Implementations

    private struct ToolPathError: Error {
        let message: String
    }

    private static func resolveSafeProjectURL(relativePath: String?, context: ToolExecutionContext) -> Result<URL, ToolPathError> {
        guard let rootPath = context.projectFolderPath, !rootPath.isEmpty else {
            return .failure(ToolPathError(message: "Error: No local folder is linked to this project. Link a folder in the Knowledge tab first."))
        }
        let rootURL = URL(fileURLWithPath: rootPath).standardizedFileURL
        guard let relativePath, !relativePath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return .success(rootURL)
        }
        let candidate = rootURL.appendingPathComponent(relativePath).standardizedFileURL
        guard candidate.path == rootURL.path || candidate.path.hasPrefix(rootURL.path + "/") else {
            return .failure(ToolPathError(message: "Error: Path '\(relativePath)' escapes the linked project folder."))
        }
        return .success(candidate)
    }

    private static func executeListFiles(subpath: String?, context: ToolExecutionContext) -> String {
        switch resolveSafeProjectURL(relativePath: subpath, context: context) {
        case .failure(let err):
            return err.message
        case .success(let folderURL):
            let files = DocumentExtractor.discoverIndexableFiles(in: folderURL)
            if files.isEmpty {
                return "No readable files found in \(folderURL.lastPathComponent)."
            }
            let rootPath = folderURL.standardizedFileURL.path
            let relativeList = files.prefix(200).map { url -> String in
                let full = url.standardizedFileURL.path
                if full.hasPrefix(rootPath + "/") {
                    return String(full.dropFirst(rootPath.count + 1))
                }
                return url.lastPathComponent
            }
            let suffix = files.count > 200 ? "\n... (\(files.count - 200) more files omitted)" : ""
            return relativeList.joined(separator: "\n") + suffix
        }
    }

    private static func executeReadFile(relativePath: String, context: ToolExecutionContext) -> String {
        guard !relativePath.isEmpty else { return "Error: Missing required argument 'path'." }
        switch resolveSafeProjectURL(relativePath: relativePath, context: context) {
        case .failure(let err):
            return err.message
        case .success(let fileURL):
            guard FileManager.default.fileExists(atPath: fileURL.path) else {
                return "Error: File not found at '\(relativePath)'."
            }
            guard let text = DocumentExtractor.extractText(from: fileURL) else {
                return "Error: Could not read text from '\(relativePath)'."
            }
            let limit = 20_000
            if text.count > limit {
                return String(text.prefix(limit)) + "\n\n[Truncated at \(limit) characters]"
            }
            return text
        }
    }

    private static func executeSearchFiles(query: String, context: ToolExecutionContext) -> String {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "Error: Missing required argument 'query'." }
        switch resolveSafeProjectURL(relativePath: nil, context: context) {
        case .failure(let err):
            return err.message
        case .success(let rootURL):
            let files = DocumentExtractor.discoverIndexableFiles(in: rootURL)
            let rootPath = rootURL.path
            var matches: [String] = []
            let lowerQuery = trimmed.lowercased()

            for file in files {
                guard let content = DocumentExtractor.extractText(from: file) else { continue }
                let relPath = file.path.hasPrefix(rootPath + "/")
                    ? String(file.path.dropFirst(rootPath.count + 1))
                    : file.lastPathComponent

                let lines = content.components(separatedBy: .newlines)
                for (index, line) in lines.enumerated() {
                    if line.lowercased().contains(lowerQuery) {
                        matches.append("\(relPath):\(index + 1): \(line.trimmingCharacters(in: .whitespaces))")
                        if matches.count >= 40 { break }
                    }
                }
                if matches.count >= 40 { break }
            }

            if matches.isEmpty {
                return "No matches found for '\(trimmed)'."
            }
            return matches.joined(separator: "\n")
        }
    }

    private static func executeWebSearch(query: String) async -> String {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "Error: Missing required argument 'query'." }

        guard let encoded = trimmed.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "https://html.duckduckgo.com/html/?q=\(encoded)") else {
            return "Error: Could not encode search query."
        }

        do {
            var request = URLRequest(url: url)
            request.timeoutInterval = 15
            request.setValue(
                "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15",
                forHTTPHeaderField: "User-Agent"
            )
            let (data, _) = try await URLSession.shared.data(for: request)
            let html = String(data: data, encoding: .utf8) ?? ""
            let results = parseDuckDuckGoHTML(html, maxResults: 6)

            if !results.isEmpty {
                var lines: [String] = ["Web search results for \"\(trimmed)\":"]
                for (index, item) in results.enumerated() {
                    lines.append("\n\(index + 1). \(item.title)")
                    lines.append("   URL: \(item.url)")
                    if !item.snippet.isEmpty {
                        lines.append("   \(item.snippet)")
                    }
                }
                return lines.joined(separator: "\n")
            }

            // Fallback to Wikipedia OpenSearch if DuckDuckGo returned no HTML results
            if let wikiResult = await executeWikipediaFallback(query: trimmed) {
                return wikiResult
            }
            return "No web search results found for '\(trimmed)'."
        } catch {
            return "Error searching the web: \(error.localizedDescription)"
        }
    }

    public struct WebSearchResult: Equatable, Sendable {
        public let title: String
        public let url: String
        public let snippet: String
    }

    public static func parseDuckDuckGoHTML(_ html: String, maxResults: Int = 6) -> [WebSearchResult] {
        guard !html.isEmpty else { return [] }
        let nsHTML = html as NSString
        let fullRange = NSRange(location: 0, length: nsHTML.length)

        // Match result anchor tags: <a ... class="result__a" href="...">Title</a>
        let linkPattern = #"<a[^>]*class="[^"]*result__a[^"]*"[^>]*href="([^"]+)"[^>]*>([\s\S]*?)</a>"#
        let snippetPattern = #"<(?:a|div|span)[^>]*class="[^"]*result__snippet[^"]*"[^>]*>([\s\S]*?)</(?:a|div|span)>"#

        guard let linkRegex = try? NSRegularExpression(pattern: linkPattern, options: [.caseInsensitive]),
              let snippetRegex = try? NSRegularExpression(pattern: snippetPattern, options: [.caseInsensitive]) else {
            return []
        }

        let linkMatches = linkRegex.matches(in: html, range: fullRange)
        let snippetMatches = snippetRegex.matches(in: html, range: fullRange)

        var results: [WebSearchResult] = []
        for (idx, match) in linkMatches.prefix(maxResults).enumerated() {
            guard match.numberOfRanges >= 3 else { continue }
            let rawHref = nsHTML.substring(with: match.range(at: 1))
            let rawTitle = nsHTML.substring(with: match.range(at: 2))

            let cleanURL = decodeDuckDuckGoRedirect(rawHref)
            let cleanTitle = stripHTMLTags(rawTitle)
            var cleanSnippet = ""
            if idx < snippetMatches.count, snippetMatches[idx].numberOfRanges >= 2 {
                cleanSnippet = stripHTMLTags(nsHTML.substring(with: snippetMatches[idx].range(at: 1)))
            }

            if !cleanTitle.isEmpty && !cleanURL.isEmpty {
                results.append(WebSearchResult(title: cleanTitle, url: cleanURL, snippet: cleanSnippet))
            }
        }
        return results
    }

    private static func decodeDuckDuckGoRedirect(_ href: String) -> String {
        let unescaped = decodeHTMLEntities(href)
        if let components = URLComponents(string: unescaped.hasPrefix("//") ? "https:" + unescaped : unescaped),
           let uddg = components.queryItems?.first(where: { $0.name == "uddg" })?.value {
            return uddg
        }
        if unescaped.hasPrefix("//") {
            return "https:" + unescaped
        }
        return unescaped
    }

    private static func stripHTMLTags(_ raw: String) -> String {
        let noTags = raw.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        let decoded = decodeHTMLEntities(noTags)
        return decoded
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func decodeHTMLEntities(_ str: String) -> String {
        str
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#x27;", with: "'")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&nbsp;", with: " ")
    }

    private static func executeWikipediaFallback(query: String) async -> String? {
        guard let encoded = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "https://en.wikipedia.org/w/api.php?action=opensearch&search=\(encoded)&limit=5&namespace=0&format=json") else {
            return nil
        }
        guard let (data, _) = try? await URLSession.shared.data(from: url),
              let array = try? JSONSerialization.jsonObject(with: data) as? [Any],
              array.count >= 4,
              let titles = array[1] as? [String],
              let urls = array[3] as? [String],
              !titles.isEmpty else {
            return nil
        }
        var lines = ["Wikipedia search results for \"\(query)\":"]
        for (i, title) in titles.enumerated() {
            let link = i < urls.count ? urls[i] : ""
            lines.append("\(i + 1). \(title) — \(link)")
        }
        return lines.joined(separator: "\n")
    }

    private static func executeFetchURL(urlString: String) async -> String {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            return "Error: Invalid URL '\(urlString)'. Must start with http:// or https://."
        }

        do {
            var request = URLRequest(url: url)
            request.timeoutInterval = 15
            let (data, response) = try await URLSession.shared.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            var text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) ?? ""

            // Lightly strip HTML tags for readability if HTML
            if text.lowercased().contains("<html") || text.lowercased().contains("<body") {
                text = text.replacingOccurrences(of: "<script[\\s\\S]*?</script>", with: " ", options: .regularExpression)
                text = text.replacingOccurrences(of: "<style[\\s\\S]*?</style>", with: " ", options: .regularExpression)
                text = text.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
                text = text.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            }

            let limit = 15_000
            if text.count > limit {
                text = String(text.prefix(limit)) + "\n\n[Truncated at \(limit) characters]"
            }
            return "HTTP \(status)\n\(text)"
        } catch {
            return "Error fetching URL: \(error.localizedDescription)"
        }
    }

    private static func executeShell(command: String, context: ToolExecutionContext) async -> String {
        let trimmed = command.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "Error: Empty shell command." }

        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: "/bin/zsh")
                process.arguments = ["-c", trimmed]

                if let folder = context.projectFolderPath, !folder.isEmpty {
                    process.currentDirectoryURL = URL(fileURLWithPath: folder)
                }

                let pipe = Pipe()
                process.standardOutput = pipe
                process.standardError = pipe

                do {
                    try process.run()
                    process.waitUntilExit()
                    let data = pipe.fileHandleForReading.readDataToEndOfFile()
                    var output = String(data: data, encoding: .utf8) ?? ""
                    let limit = 15_000
                    if output.count > limit {
                        output = String(output.prefix(limit)) + "\n\n[Truncated at \(limit) characters]"
                    }
                    let exitCode = process.terminationStatus
                    continuation.resume(returning: "Exit code: \(exitCode)\n\(output)")
                } catch {
                    continuation.resume(returning: "Error running shell command: \(error.localizedDescription)")
                }
            }
        }
    }
}
