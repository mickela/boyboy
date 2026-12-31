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
    public static let agentToolNames: Set<String> = [
        "list_directory",
        "find_files",
        "read_file",
        "search_files",
        "create_file",
        "create_pdf",
        "create_docx",
        "create_xlsx",
        "create_pptx",
        "write_file",
        "unzip_archive",
        "copy_file",
        "run_shell"
    ]

    public static let allTools: [BoyboyToolDescriptor] = [
        BoyboyToolDescriptor(
            name: "list_directory",
            displayName: "List Directory",
            iconName: "folder",
            summary: "Lists files and folders in any directory (supports ~, ~/Downloads, or relative project paths).",
            requiresApproval: false,
            definition: OllamaToolDefinition(
                function: .init(
                    name: "list_directory",
                    description: "List files and subdirectories in a folder on macOS. Supports absolute paths, ~ paths (like ~/Downloads or ~/Documents), or paths relative to the linked project folder.",
                    parameters: .init(
                        properties: [
                            "path": .init(type: "string", description: "Directory path to list (e.g. '~/Downloads', '/Users/mac/Documents/projects', or '.' for project root).")
                        ],
                        required: ["path"]
                    )
                )
            )
        ),
        BoyboyToolDescriptor(
            name: "find_files",
            displayName: "Find Files / Folders",
            iconName: "doc.text.magnifyingglass",
            summary: "Finds files or folders by name inside a directory (e.g. find a project folder or zip file).",
            requiresApproval: false,
            definition: OllamaToolDefinition(
                function: .init(
                    name: "find_files",
                    description: "Recursively search for files or folders whose name contains a case-insensitive query inside a base directory (e.g. '~/Documents', '~/Downloads', or project root).",
                    parameters: .init(
                        properties: [
                            "query": .init(type: "string", description: "Filename or folder name substring to search for (e.g. 'boyboy', 'Assets.xcassets', 'Untitled Design.zip')."),
                            "directory": .init(type: "string", description: "Base directory to search in (defaults to user home or project folder). Supports ~ paths like '~/Documents'.")
                        ],
                        required: ["query"]
                    )
                )
            )
        ),
        BoyboyToolDescriptor(
            name: "list_project_files",
            displayName: "List Project Files",
            iconName: "folder.badge.gearshape",
            summary: "Lists indexable files inside the project's linked folder.",
            requiresApproval: false,
            definition: OllamaToolDefinition(
                function: .init(
                    name: "list_project_files",
                    description: "List readable source/document files in the current project's linked folder or a relative subdirectory.",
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
            displayName: "Read File",
            iconName: "doc.text",
            summary: "Reads a text, Markdown, code, JSON, or PDF file (supports ~, absolute, or project-relative paths).",
            requiresApproval: false,
            definition: OllamaToolDefinition(
                function: .init(
                    name: "read_file",
                    description: "Read the text contents of a file on macOS (supports absolute paths, ~ paths, or paths relative to the linked project folder).",
                    parameters: .init(
                        properties: [
                            "path": .init(type: "string", description: "Path to the file to read.")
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
            summary: "Searches for a text query inside files in the project folder.",
            requiresApproval: false,
            definition: OllamaToolDefinition(
                function: .init(
                    name: "search_files",
                    description: "Search for a case-insensitive text substring across files in the current project folder or a specified directory.",
                    parameters: .init(
                        properties: [
                            "query": .init(type: "string", description: "Text substring to search for."),
                            "directory": .init(type: "string", description: "Optional directory path to search in (defaults to linked project folder).")
                        ],
                        required: ["query"]
                    )
                )
            )
        ),
        BoyboyToolDescriptor(
            name: "unzip_archive",
            displayName: "Unzip Archive",
            iconName: "doc.zipper",
            summary: "Extracts a .zip file cleanly to a destination folder (handles spaces automatically, asks for approval).",
            requiresApproval: true,
            definition: OllamaToolDefinition(
                function: .init(
                    name: "unzip_archive",
                    description: "Extract a .zip archive to a destination directory (creates the directory if needed and overwrites existing files). Always use this instead of run_shell for unzipping.",
                    parameters: .init(
                        properties: [
                            "zip_path": .init(type: "string", description: "Full or ~ path to the .zip file (e.g. '~/Downloads/Untitled Design.zip')."),
                            "destination_dir": .init(type: "string", description: "Full or ~ path to the folder where contents should be extracted.")
                        ],
                        required: ["zip_path", "destination_dir"]
                    )
                )
            )
        ),
        BoyboyToolDescriptor(
            name: "copy_file",
            displayName: "Copy File",
            iconName: "doc.on.doc",
            summary: "Copies a file or folder to a destination path (overwrites if needed, asks for approval).",
            requiresApproval: true,
            definition: OllamaToolDefinition(
                function: .init(
                    name: "copy_file",
                    description: "Copy a file or folder from source_path to destination_path (creates parent directories and overwrites existing file if present). Always use this instead of run_shell cp.",
                    parameters: .init(
                        properties: [
                            "source_path": .init(type: "string", description: "Full or ~ path to the source file or folder."),
                            "destination_path": .init(type: "string", description: "Full or ~ path to the destination file path (or destination folder).")
                        ],
                        required: ["source_path", "destination_path"]
                    )
                )
            )
        ),
        BoyboyToolDescriptor(
            name: "create_file",
            displayName: "Create File",
            iconName: "doc.badge.plus",
            summary: "Creates a new file with the given content and parent folders (asks for approval; won't overwrite unless overwrite=true).",
            requiresApproval: true,
            definition: OllamaToolDefinition(
                function: .init(
                    name: "create_file",
                    description: "Create a brand-new file at path with the provided text content, creating parent directories automatically. Fails if the file already exists unless overwrite is set to true.",
                    parameters: .init(
                        properties: [
                            "path": .init(type: "string", description: "Full, ~, or project-relative path for the new file."),
                            "content": .init(type: "string", description: "The text content to write into the new file."),
                            "overwrite": .init(type: "boolean", description: "Optional: set true to overwrite if the file already exists (defaults to false).")
                        ],
                        required: ["path", "content"]
                    )
                )
            )
        ),
        BoyboyToolDescriptor(
            name: "create_pdf",
            displayName: "Create PDF",
            iconName: "doc.richtext",
            summary: "Generates a styled, editorial multi-page PDF (.pdf) with header banner, tables, and page numbers (asks for approval).",
            requiresApproval: true,
            definition: OllamaToolDefinition(
                function: .init(
                    name: "create_pdf",
                    description: "Create a polished, formatted PDF document (.pdf) with a styled title header banner, section headings, bullet lists, Markdown tables (| Col | Col |), and page numbers. Always organize content cleanly into short paragraphs (2-4 sentences), bullet lists, and tables—NEVER dump raw walls of scraped text. Format all numbers and currencies consistently (e.g. £277,000, $1,200).",
                    parameters: .init(
                        properties: [
                            "path": .init(type: "string", description: "Destination .pdf file path (e.g. '~/Downloads/nigeria.pdf' or 'report.pdf')."),
                            "title": .init(type: "string", description: "Document title displayed in the styled top header banner."),
                            "content": .init(type: "string", description: "Clean, well-structured Markdown using ## headings, concise paragraphs, - bullet lists, and | tables |.")
                        ],
                        required: ["path", "content"]
                    )
                )
            )
        ),
        BoyboyToolDescriptor(
            name: "create_docx",
            displayName: "Create Word Doc (.docx)",
            iconName: "doc.text.fill",
            summary: "Generates a real Microsoft Word / Pages (.docx) document from Markdown (asks for approval).",
            requiresApproval: true,
            definition: OllamaToolDefinition(
                function: .init(
                    name: "create_docx",
                    description: "Create a real Microsoft Word (.docx) document natively on macOS from Markdown content (headings, bold, italic, bullet/numbered lists). Always use this tool when asked for a Word document or .docx file.",
                    parameters: .init(
                        properties: [
                            "path": .init(type: "string", description: "Destination .docx file path (e.g. '~/Downloads/report.docx')."),
                            "title": .init(type: "string", description: "Optional document title."),
                            "content": .init(type: "string", description: "Full document body in Markdown.")
                        ],
                        required: ["path", "content"]
                    )
                )
            )
        ),
        BoyboyToolDescriptor(
            name: "create_xlsx",
            displayName: "Create Spreadsheet (.xlsx)",
            iconName: "tablecells",
            summary: "Generates a real Excel / Numbers (.xlsx) workbook with styled headers and live formulas (asks for approval).",
            requiresApproval: true,
            definition: OllamaToolDefinition(
                function: .init(
                    name: "create_xlsx",
                    description: "Create a real Excel (.xlsx) spreadsheet natively on macOS with styled headers, numbers, and live Excel formulas (prefix formula cells with '=', e.g. '=SUM(B2:B5)'). Always use this when asked for a spreadsheet or .xlsx file.",
                    parameters: .init(
                        properties: [
                            "path": .init(type: "string", description: "Destination .xlsx file path (e.g. '~/Downloads/budget.xlsx')."),
                            "sheet_name": .init(type: "string", description: "Optional worksheet name (defaults to 'Sheet1')."),
                            "csv_data": .init(type: "string", description: "Table rows as CSV lines (first line is headers; formulas start with '=', e.g. 'Item,Cost\\nRent,1200\\nFood,400\\nTotal,=SUM(B2:B3)').")
                        ],
                        required: ["path", "csv_data"]
                    )
                )
            )
        ),
        BoyboyToolDescriptor(
            name: "create_pptx",
            displayName: "Create Slides (.pptx)",
            iconName: "rectangle.on.rectangle",
            summary: "Generates a real widescreen 16:9 PowerPoint / Keynote (.pptx) slide deck from Markdown (asks for approval).",
            requiresApproval: true,
            definition: OllamaToolDefinition(
                function: .init(
                    name: "create_pptx",
                    description: "Create a real PowerPoint / Keynote (.pptx) widescreen presentation natively on macOS. Separate slides with '---' in Markdown (e.g. '# Deck Title\\nSubtitle\\n---\\n## Slide 2\\n- Point 1\\n- Point 2'). Always use this when asked for slides or a presentation.",
                    parameters: .init(
                        properties: [
                            "path": .init(type: "string", description: "Destination .pptx file path (e.g. '~/Downloads/pitch.pptx')."),
                            "title": .init(type: "string", description: "Optional deck title."),
                            "slides_markdown": .init(type: "string", description: "Slides written in Markdown, separated by '---' lines. Use '# Title' for slide titles and '- bullet' for bullet points.")
                        ],
                        required: ["path", "slides_markdown"]
                    )
                )
            )
        ),
        BoyboyToolDescriptor(
            name: "read_skill",
            displayName: "Read Skill",
            iconName: "wand.and.stars",
            summary: "Loads full instructions from an installed Boyboy Skill (SKILL.md) on demand.",
            requiresApproval: false,
            definition: OllamaToolDefinition(
                function: .init(
                    name: "read_skill",
                    description: "Load the full markdown instructions of an available Boyboy Skill by name.",
                    parameters: .init(
                        properties: [
                            "name": .init(type: "string", description: "The exact name of the skill from <available_skills>.")
                        ],
                        required: ["name"]
                    )
                )
            )
        ),
        BoyboyToolDescriptor(
            name: "write_file",
            displayName: "Write File",
            iconName: "square.and.pencil",
            summary: "Creates or overwrites a text/JSON/code file (asks for your approval first).",
            requiresApproval: true,
            definition: OllamaToolDefinition(
                function: .init(
                    name: "write_file",
                    description: "Create or overwrite a text file (creating parent directories automatically). Requires user approval before writing.",
                    parameters: .init(
                        properties: [
                            "path": .init(type: "string", description: "Full or ~ path of the file to write (e.g. '~/Documents/projects/boyboy/boyboy/Assets.xcassets/AppIcon.appiconset/Contents.json')."),
                            "content": .init(type: "string", description: "The full text content to write into the file.")
                        ],
                        required: ["path", "content"]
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
            summary: "Runs a zsh command on macOS (asks for your approval first).",
            requiresApproval: true,
            definition: OllamaToolDefinition(
                function: .init(
                    name: "run_shell",
                    description: "Run a zsh shell command on macOS (e.g., unzip, cp, sips, git, swift). Always quote paths with spaces properly (do NOT put backslashes inside double quotes). Requires user approval.",
                    parameters: .init(
                        properties: [
                            "command": .init(type: "string", description: "The zsh command line to execute."),
                            "working_directory": .init(type: "string", description: "Optional working directory path (supports ~). Defaults to linked project folder or home directory.")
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
        case "list_directory":
            return executeListDirectory(path: args["path"]?.stringValue ?? ".", context: context)
        case "find_files":
            return executeFindFiles(
                query: args["query"]?.stringValue ?? "",
                directory: args["directory"]?.stringValue,
                context: context
            )
        case "list_project_files":
            return executeListFiles(subpath: args["subpath"]?.stringValue, context: context)
        case "read_file":
            return executeReadFile(path: args["path"]?.stringValue ?? "", context: context)
        case "search_files":
            return executeSearchFiles(
                query: args["query"]?.stringValue ?? "",
                directory: args["directory"]?.stringValue,
                context: context
            )
        case "unzip_archive":
            return await executeUnzipArchive(
                zipPath: args["zip_path"]?.stringValue ?? "",
                destinationDir: args["destination_dir"]?.stringValue ?? "",
                context: context
            )
        case "copy_file":
            return executeCopyFile(
                sourcePath: args["source_path"]?.stringValue ?? "",
                destinationPath: args["destination_path"]?.stringValue ?? "",
                context: context
            )
        case "create_file":
            return executeCreateFile(
                path: args["path"]?.stringValue ?? "",
                content: args["content"]?.stringValue ?? "",
                overwrite: args["overwrite"]?.boolValue ?? false,
                context: context
            )
        case "create_pdf":
            return await executeCreatePDF(
                path: args["path"]?.stringValue ?? "",
                title: args["title"]?.stringValue,
                content: args["content"]?.stringValue ?? "",
                context: context
            )
        case "create_docx":
            return executeCreateDocx(
                path: args["path"]?.stringValue ?? "",
                title: args["title"]?.stringValue,
                content: args["content"]?.stringValue ?? "",
                context: context
            )
        case "create_xlsx":
            return executeCreateXlsx(
                path: args["path"]?.stringValue ?? "",
                sheetName: args["sheet_name"]?.stringValue ?? "Sheet1",
                csvData: args["csv_data"]?.stringValue ?? "",
                context: context
            )
        case "create_pptx":
            return executeCreatePptx(
                path: args["path"]?.stringValue ?? "",
                title: args["title"]?.stringValue,
                slidesMarkdown: args["slides_markdown"]?.stringValue ?? "",
                context: context
            )
        case "read_skill":
            return executeReadSkill(
                name: args["name"]?.stringValue ?? "",
                context: context
            )
        case "write_file":
            return executeWriteFile(
                path: args["path"]?.stringValue ?? "",
                content: args["content"]?.stringValue ?? "",
                context: context
            )
        case "web_search":
            return await executeWebSearch(query: args["query"]?.stringValue ?? "")
        case "fetch_url":
            return await executeFetchURL(urlString: args["url"]?.stringValue ?? "")
        case "run_shell":
            return await executeShell(
                command: args["command"]?.stringValue ?? "",
                workingDirectory: args["working_directory"]?.stringValue,
                context: context
            )
        default:
            return "Error: Unknown tool '\(name)'."
        }
    }

    // MARK: - Path Resolution Helpers

    private struct ToolPathError: Error {
        let message: String
    }

    /// Resolves `~`, absolute paths, or paths relative to the project folder (or user home if unlinked).
    public static func resolveFlexibleURL(_ rawPath: String, context: ToolExecutionContext) -> URL {
        let trimmed = rawPath.trimmingCharacters(in: .whitespacesAndNewlines)
        let expanded = (trimmed as NSString).expandingTildeInPath
        if expanded.hasPrefix("/") {
            return URL(fileURLWithPath: expanded).standardizedFileURL
        }
        let basePath = (context.projectFolderPath?.isEmpty == false)
            ? context.projectFolderPath!
            : FileManager.default.homeDirectoryForCurrentUser.path
        return URL(fileURLWithPath: basePath)
            .appendingPathComponent(expanded)
            .standardizedFileURL
    }

    /// Strict project-scoped path resolution for project-only tools.
    private static func resolveSafeProjectURL(relativePath: String?, context: ToolExecutionContext) -> Result<URL, ToolPathError> {
        guard let rootPath = context.projectFolderPath, !rootPath.isEmpty else {
            return .failure(ToolPathError(message: "Error: No local folder is linked to this project. Link a folder in the Knowledge tab or use list_directory/find_files with a full or ~ path."))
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

    // MARK: - Filesystem Tools

    private static func executeListDirectory(path: String, context: ToolExecutionContext) -> String {
        let url = resolveFlexibleURL(path, context: context)
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDir) else {
            return "Error: Directory does not exist at '\(url.path)'."
        }
        guard isDir.boolValue else {
            return "Error: '\(url.path)' is a file, not a directory."
        }

        do {
            let items = try fm.contentsOfDirectory(
                at: url,
                includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey],
                options: [.skipsHiddenFiles]
            )
            .sorted { $0.lastPathComponent.localizedCaseInsensitiveCompare($1.lastPathComponent) == .orderedAscending }

            if items.isEmpty {
                return "Directory '\(url.path)' is empty."
            }

            var lines: [String] = ["Contents of \(url.path):"]
            for item in items.prefix(150) {
                let values = try? item.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey])
                if values?.isDirectory == true {
                    lines.append("  [DIR]  \(item.lastPathComponent)/")
                } else {
                    let size = ByteCountFormatter.string(fromByteCount: Int64(values?.fileSize ?? 0), countStyle: .file)
                    lines.append("  [FILE] \(item.lastPathComponent) (\(size))")
                }
            }
            if items.count > 150 {
                lines.append("... (\(items.count - 150) more items omitted)")
            }
            return lines.joined(separator: "\n")
        } catch {
            return "Error listing '\(url.path)': \(error.localizedDescription)"
        }
    }

    private static func executeFindFiles(query: String, directory: String?, context: ToolExecutionContext) -> String {
        let trimmedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedQuery.isEmpty else { return "Error: Missing required argument 'query'." }

        let baseURL: URL
        if let directory, !directory.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            baseURL = resolveFlexibleURL(directory, context: context)
        } else if let projectPath = context.projectFolderPath, !projectPath.isEmpty {
            baseURL = URL(fileURLWithPath: projectPath).standardizedFileURL
        } else {
            baseURL = FileManager.default.homeDirectoryForCurrentUser
        }

        let fm = FileManager.default
        guard fm.fileExists(atPath: baseURL.path) else {
            return "Error: Search directory does not exist at '\(baseURL.path)'."
        }

        let skipDirs: Set<String> = [
            ".git", ".build", ".swiftpm", "node_modules", "DerivedData", "Library",
            "Pods", ".Trash", ".cache", ".npm", ".cargo", "Applications", "Movies", "Music", "Pictures"
        ]

        guard let enumerator = fm.enumerator(
            at: baseURL,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else {
            return "Error: Could not enumerate '\(baseURL.path)'."
        }

        let lowerQuery = trimmedQuery.lowercased()
        var matches: [String] = []
        var scanned = 0
        let maxScanned = 15_000

        while let item = enumerator.nextObject() as? URL {
            scanned += 1
            if scanned > maxScanned { break }

            let name = item.lastPathComponent
            let isDir = (try? item.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false

            if name.lowercased().contains(lowerQuery) {
                matches.append(isDir ? "[DIR]  \(item.path)" : "[FILE] \(item.path)")
                if matches.count >= 40 { break }
            }

            if isDir && skipDirs.contains(name) {
                enumerator.skipDescendants()
            }
        }

        if matches.isEmpty {
            return "No files or folders matching '\(trimmedQuery)' found under \(baseURL.path)."
        }
        return "Found \(matches.count) match(es) under \(baseURL.path):\n" + matches.joined(separator: "\n")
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

    private static func executeReadFile(path: String, context: ToolExecutionContext) -> String {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "Error: Missing required argument 'path'." }

        let fileURL: URL
        if trimmed.hasPrefix("/") || trimmed.hasPrefix("~") {
            fileURL = resolveFlexibleURL(trimmed, context: context)
        } else {
            switch resolveSafeProjectURL(relativePath: trimmed, context: context) {
            case .failure(let err):
                return err.message
            case .success(let url):
                fileURL = url
            }
        }

        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            return "Error: File not found at '\(fileURL.path)'."
        }
        guard let text = DocumentExtractor.extractText(from: fileURL) else {
            return "Error: Could not read text from '\(fileURL.path)'."
        }
        let limit = 20_000
        if text.count > limit {
            return String(text.prefix(limit)) + "\n\n[Truncated at \(limit) characters]"
        }
        return text
    }

    private static func executeUnzipArchive(
        zipPath: String,
        destinationDir: String,
        context: ToolExecutionContext
    ) async -> String {
        let trimmedZip = zipPath.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedDest = destinationDir.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedZip.isEmpty, !trimmedDest.isEmpty else {
            return "Error: Both 'zip_path' and 'destination_dir' are required."
        }

        let zipURL = resolveFlexibleURL(trimmedZip, context: context)
        let destURL = resolveFlexibleURL(trimmedDest, context: context)

        guard FileManager.default.fileExists(atPath: zipURL.path) else {
            return "Error: Zip file not found at '\(zipURL.path)'."
        }

        do {
            try FileManager.default.createDirectory(at: destURL, withIntermediateDirectories: true)
        } catch {
            return "Error creating destination directory '\(destURL.path)': \(error.localizedDescription)"
        }

        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
                process.arguments = ["-o", zipURL.path, "-d", destURL.path]

                let pipe = Pipe()
                process.standardOutput = pipe
                process.standardError = pipe

                do {
                    try process.run()
                    process.waitUntilExit()
                    let data = pipe.fileHandleForReading.readDataToEndOfFile()
                    let output = String(data: data, encoding: .utf8) ?? ""
                    let exitCode = process.terminationStatus
                    if exitCode == 0 {
                        let extracted = (try? FileManager.default.contentsOfDirectory(atPath: destURL.path))?.sorted() ?? []
                        let list = extracted.map { "  - \(destURL.path)/\($0)" }.joined(separator: "\n")
                        continuation.resume(returning: "Successfully extracted '\(zipURL.lastPathComponent)' to '\(destURL.path)'.\nContents now in destination:\n\(list)")
                    } else {
                        continuation.resume(returning: "Unzip failed (exit code \(exitCode)):\n\(output)")
                    }
                } catch {
                    continuation.resume(returning: "Error running unzip: \(error.localizedDescription)")
                }
            }
        }
    }

    private static func executeCopyFile(
        sourcePath: String,
        destinationPath: String,
        context: ToolExecutionContext
    ) -> String {
        let trimmedSrc = sourcePath.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedDst = destinationPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedSrc.isEmpty, !trimmedDst.isEmpty else {
            return "Error: Both 'source_path' and 'destination_path' are required."
        }

        let fm = FileManager.default
        let srcURL = resolveFlexibleURL(trimmedSrc, context: context)
        var dstURL = resolveFlexibleURL(trimmedDst, context: context)

        guard fm.fileExists(atPath: srcURL.path) else {
            return "Error: Source does not exist at '\(srcURL.path)'."
        }

        // If destination is an existing directory, copy into it keeping the source filename
        var dstIsDir: ObjCBool = false
        if fm.fileExists(atPath: dstURL.path, isDirectory: &dstIsDir), dstIsDir.boolValue {
            dstURL = dstURL.appendingPathComponent(srcURL.lastPathComponent)
        }

        do {
            try fm.createDirectory(at: dstURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            if fm.fileExists(atPath: dstURL.path) {
                try fm.removeItem(at: dstURL)
            }
            try fm.copyItem(at: srcURL, to: dstURL)
            return "Successfully copied '\(srcURL.path)' to '\(dstURL.path)'."
        } catch {
            return "Error copying '\(srcURL.path)' to '\(dstURL.path)': \(error.localizedDescription)"
        }
    }

    private static func executeCreateFile(
        path: String,
        content: String,
        overwrite: Bool,
        context: ToolExecutionContext
    ) -> String {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "Error: Missing required argument 'path'." }
        let fileURL = resolveFlexibleURL(trimmed, context: context)
        let fm = FileManager.default

        if fm.fileExists(atPath: fileURL.path) && !overwrite {
            return "Error: File already exists at '\(fileURL.path)'. Pass overwrite: true or use write_file to replace it."
        }

        do {
            try fm.createDirectory(
                at: fileURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try content.write(to: fileURL, atomically: true, encoding: .utf8)
            return "Successfully created file at \(fileURL.path) (\(content.count) characters)."
        } catch {
            return "Error creating file '\(fileURL.path)': \(error.localizedDescription)"
        }
    }

    private static func executeCreatePDF(
        path: String,
        title: String?,
        content: String,
        context: ToolExecutionContext
    ) async -> String {
        var trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "Error: Missing required argument 'path'." }
        guard !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return "Error: Missing required argument 'content'."
        }
        if !trimmed.lowercased().hasSuffix(".pdf") {
            trimmed += ".pdf"
        }
        let outputURL = resolveFlexibleURL(trimmed, context: context)
        do {
            let result = try await MainActor.run {
                try PDFGenerator.generatePDF(content: content, title: title, outputURL: outputURL)
            }
            let sizeStr = ByteCountFormatter.string(fromByteCount: result.fileSize, countStyle: .file)
            return "Successfully created PDF at \(outputURL.path) (\(result.pageCount) page(s), \(sizeStr))."
        } catch {
            return "Error creating PDF at '\(outputURL.path)': \(error.localizedDescription)"
        }
    }

    private static func executeCreateDocx(
        path: String,
        title: String?,
        content: String,
        context: ToolExecutionContext
    ) -> String {
        var trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "Error: Missing required argument 'path'." }
        guard !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return "Error: Missing required argument 'content'."
        }
        if !trimmed.lowercased().hasSuffix(".docx") {
            trimmed += ".docx"
        }
        let outputURL = resolveFlexibleURL(trimmed, context: context)
        do {
            let size = try OfficeDocumentGenerator.generateDocx(content: content, title: title, outputURL: outputURL)
            let sizeStr = ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
            return "Successfully created Word document at \(outputURL.path) (\(sizeStr))."
        } catch {
            return "Error creating Word document at '\(outputURL.path)': \(error.localizedDescription)"
        }
    }

    private static func executeCreateXlsx(
        path: String,
        sheetName: String,
        csvData: String,
        context: ToolExecutionContext
    ) -> String {
        var trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "Error: Missing required argument 'path'." }
        let lines = csvData
            .replacingOccurrences(of: "\r\n", with: "\n")
            .components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        guard !lines.isEmpty else { return "Error: Missing required argument 'csv_data'." }

        if !trimmed.lowercased().hasSuffix(".xlsx") {
            trimmed += ".xlsx"
        }
        let parsedRows = lines.map { parseCSVLine($0) }
        let headers = parsedRows.first ?? []
        let dataRows = Array(parsedRows.dropFirst())
        let outputURL = resolveFlexibleURL(trimmed, context: context)

        do {
            let result = try OfficeDocumentGenerator.generateXlsx(
                sheetName: sheetName,
                headers: headers,
                rows: dataRows,
                outputURL: outputURL
            )
            let sizeStr = ByteCountFormatter.string(fromByteCount: result.fileSize, countStyle: .file)
            return "Successfully created Excel workbook at \(outputURL.path) (\(result.rowCount) row(s), \(sizeStr))."
        } catch {
            return "Error creating Excel workbook at '\(outputURL.path)': \(error.localizedDescription)"
        }
    }

    private static func executeCreatePptx(
        path: String,
        title: String?,
        slidesMarkdown: String,
        context: ToolExecutionContext
    ) -> String {
        var trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "Error: Missing required argument 'path'." }
        guard !slidesMarkdown.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return "Error: Missing required argument 'slides_markdown'."
        }
        if !trimmed.lowercased().hasSuffix(".pptx") {
            trimmed += ".pptx"
        }
        let slides = OfficeDocumentGenerator.parseSlidesFromMarkdown(slidesMarkdown, fallbackTitle: title)
        let outputURL = resolveFlexibleURL(trimmed, context: context)
        do {
            let result = try OfficeDocumentGenerator.generatePptx(slides: slides, outputURL: outputURL)
            let sizeStr = ByteCountFormatter.string(fromByteCount: result.fileSize, countStyle: .file)
            return "Successfully created PowerPoint presentation at \(outputURL.path) (\(result.slideCount) slide(s), \(sizeStr))."
        } catch {
            return "Error creating presentation at '\(outputURL.path)': \(error.localizedDescription)"
        }
    }

    private static func parseCSVLine(_ line: String) -> [String] {
        var fields: [String] = []
        var current = ""
        var inQuotes = false
        var iterator = line.makeIterator()
        while let ch = iterator.next() {
            if ch == "\"" {
                inQuotes.toggle()
            } else if ch == "," && !inQuotes {
                fields.append(current.trimmingCharacters(in: .whitespaces))
                current = ""
            } else {
                current.append(ch)
            }
        }
        fields.append(current.trimmingCharacters(in: .whitespaces))
        return fields
    }

    private static func executeReadSkill(name: String, context: ToolExecutionContext) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "Error: Missing required argument 'name'." }
        let skills = CustomizationManager.loadSkills(projectFolderPath: context.projectFolderPath)
        let lower = trimmed.lowercased()
        let slug = CustomizationManager.sanitizeSlug(trimmed)

        if let match = skills.first(where: {
            $0.name.lowercased() == lower || CustomizationManager.sanitizeSlug($0.name) == slug
        }) {
            return """
            # Skill: \(match.name) (\(match.scope.rawValue))
            Description: \(match.description)

            \(match.body)
            """
        }

        let available = skills.map(\.name).joined(separator: ", ")
        return "Error: Skill '\(trimmed)' not found. Available skills: \(available.isEmpty ? "(none)" : available)"
    }

    private static func executeWriteFile(path: String, content: String, context: ToolExecutionContext) -> String {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "Error: Missing required argument 'path'." }
        let fileURL = resolveFlexibleURL(trimmed, context: context)
        do {
            try FileManager.default.createDirectory(
                at: fileURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try content.write(to: fileURL, atomically: true, encoding: .utf8)
            return "Successfully wrote \(content.count) characters to \(fileURL.path)"
        } catch {
            return "Error writing file '\(fileURL.path)': \(error.localizedDescription)"
        }
    }

    private static func executeSearchFiles(query: String, directory: String?, context: ToolExecutionContext) -> String {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "Error: Missing required argument 'query'." }

        let rootURL: URL
        if let directory, !directory.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            rootURL = resolveFlexibleURL(directory, context: context)
        } else {
            switch resolveSafeProjectURL(relativePath: nil, context: context) {
            case .failure(let err):
                return err.message
            case .success(let url):
                rootURL = url
            }
        }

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
            return "No matches found for '\(trimmed)' in \(rootURL.path)."
        }
        return matches.joined(separator: "\n")
    }

    // MARK: - Web Tools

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
            .replacingOccurrences(of: "&pound;", with: "£")
            .replacingOccurrences(of: "&#163;", with: "£")
            .replacingOccurrences(of: "&#8358;", with: "₦")
            .replacingOccurrences(of: "&#x20A6;", with: "₦")
            .replacingOccurrences(of: "&#x20a6;", with: "₦")
            .replacingOccurrences(of: "&euro;", with: "€")
            .replacingOccurrences(of: "&mdash;", with: "—")
            .replacingOccurrences(of: "&ndash;", with: "–")
            .replacingOccurrences(of: "&rsquo;", with: "'")
            .replacingOccurrences(of: "&lsquo;", with: "'")
            .replacingOccurrences(of: "&rdquo;", with: "\"")
            .replacingOccurrences(of: "&ldquo;", with: "\"")
            .replacingOccurrences(of: "&bull;", with: "•")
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

            if text.lowercased().contains("<html") || text.lowercased().contains("<body") {
                // Remove non-content tags first
                text = text.replacingOccurrences(of: "<script[\\s\\S]*?</script>", with: "", options: [.regularExpression, .caseInsensitive])
                text = text.replacingOccurrences(of: "<style[\\s\\S]*?</style>", with: "", options: [.regularExpression, .caseInsensitive])
                text = text.replacingOccurrences(of: "<noscript[\\s\\S]*?</noscript>", with: "", options: [.regularExpression, .caseInsensitive])
                text = text.replacingOccurrences(of: "<svg[\\s\\S]*?</svg>", with: "", options: [.regularExpression, .caseInsensitive])
                // Preserve semantic headings, lists, and paragraph breaks so the model never receives a giant lump of text
                text = text.replacingOccurrences(of: "<h1[^>]*>", with: "\n\n# ", options: [.regularExpression, .caseInsensitive])
                text = text.replacingOccurrences(of: "<h2[^>]*>", with: "\n\n## ", options: [.regularExpression, .caseInsensitive])
                text = text.replacingOccurrences(of: "<h3[^>]*>", with: "\n\n### ", options: [.regularExpression, .caseInsensitive])
                text = text.replacingOccurrences(of: "<li[^>]*>", with: "\n- ", options: [.regularExpression, .caseInsensitive])
                text = text.replacingOccurrences(of: "</(p|div|section|article|h1|h2|h3|h4|tr|header|footer)>", with: "\n\n", options: [.regularExpression, .caseInsensitive])
                text = text.replacingOccurrences(of: "<br\\s*/?>", with: "\n", options: [.regularExpression, .caseInsensitive])
                text = text.replacingOccurrences(of: "<[^>]+>", with: " ", options: [.regularExpression])
                text = decodeHTMLEntities(text)
                // Collapse horizontal whitespace while keeping paragraph newlines
                text = text.replacingOccurrences(of: "[ \\t]+", with: " ", options: .regularExpression)
                text = text.replacingOccurrences(of: "\\n[ \\t]+", with: "\n", options: .regularExpression)
                text = text.replacingOccurrences(of: "\\n{3,}", with: "\n\n", options: .regularExpression)
                text = text.trimmingCharacters(in: .whitespacesAndNewlines)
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

    // MARK: - Shell Tool

    private static func executeShell(
        command: String,
        workingDirectory: String?,
        context: ToolExecutionContext
    ) async -> String {
        let trimmed = command.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "Error: Empty shell command." }

        let cwdURL: URL
        if let workingDirectory, !workingDirectory.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            cwdURL = resolveFlexibleURL(workingDirectory, context: context)
        } else if let folder = context.projectFolderPath, !folder.isEmpty {
            cwdURL = URL(fileURLWithPath: folder).standardizedFileURL
        } else {
            cwdURL = FileManager.default.homeDirectoryForCurrentUser
        }

        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: "/bin/zsh")
                process.arguments = ["-l", "-c", trimmed]
                process.currentDirectoryURL = cwdURL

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
                    var result = "Working directory: \(cwdURL.path)\nExit code: \(exitCode)\n\(output)"
                    let lower = output.lowercased()
                    if exitCode != 0 || lower.contains("failed") || lower.contains("usage: unzip") || lower.contains("no such file") {
                        result += "\n[Hint: Command had an error. Do NOT nest quotes like \"'...'\" or put backslashes inside double quotes. For unzipping or copying files, use the dedicated `unzip_archive` and `copy_file` tools instead of `run_shell`.]"
                    }
                    continuation.resume(returning: result)
                } catch {
                    continuation.resume(returning: "Working directory: \(cwdURL.path)\nError running shell command: \(error.localizedDescription)")
                }
            }
        }
    }
}
