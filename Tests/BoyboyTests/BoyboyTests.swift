import Foundation
import SwiftData
import Testing
@testable import Boyboy

@Suite("Boyboy Core Tests")
struct BoyboyTests {
    @Test("Conversation branching preserves history and resolves active branch")
    @MainActor
    func conversationBranching() throws {
        let container = try DatabaseStore.makeContainer(inMemory: true)
        let context = container.mainContext

        let project = Project(name: "Test Project")
        context.insert(project)

        let conv = Conversation(title: "Branch Test", modelName: "llama3.2", project: project)
        context.insert(conv)

        let user1 = Message(role: .user, content: "Hello", conversation: conv)
        context.insert(user1)

        let assistant1 = Message(role: .assistant, content: "Hi v1", parentID: user1.id, conversation: conv)
        context.insert(assistant1)

        // Regenerate creates a sibling assistant message under user1
        let assistant2 = Message(role: .assistant, content: "Hi v2", parentID: user1.id, conversation: conv)
        context.insert(assistant2)

        conv.activeLeafID = assistant2.id
        try context.save()

        let active = conv.activeBranchMessages()
        #expect(active.count == 2)
        #expect(active.first?.content == "Hello")
        #expect(active.last?.content == "Hi v2")

        let siblings = conv.siblings(of: assistant2)
        #expect(siblings.count == 2)
    }

    @Test("Automation nextRun calculation works for interval and daily schedules")
    func automationScheduleComputation() {
        let base = Date(timeIntervalSince1970: 1_700_000_000)
        let nextInterval = Automation.computeNextRun(
            scheduleType: .interval,
            intervalMinutes: 30,
            dailyHour: 9,
            dailyMinute: 0,
            from: base
        )
        #expect(Int(nextInterval.timeIntervalSince(base)) == 1800)

        let nextDaily = Automation.computeNextRun(
            scheduleType: .daily,
            intervalMinutes: 60,
            dailyHour: 9,
            dailyMinute: 15,
            from: base
        )
        #expect(nextDaily > base)
    }

    @Test("Seed defaults creates General project and built-in presets")
    @MainActor
    func seedDefaults() throws {
        let container = try DatabaseStore.makeContainer(inMemory: true)
        let context = container.mainContext

        DatabaseStore.seedDefaultsIfNeeded(context: context)

        let projects = try context.fetch(FetchDescriptor<Project>())
        let presets = try context.fetch(FetchDescriptor<PromptPreset>())

        #expect(projects.count == 1)
        #expect(projects.first?.name == "General")
        #expect(presets.count == 3)
    }

    @Test("VectorMath packs/unpacks floats and computes vDSP cosine similarity")
    func vectorMathCosineSimilarity() {
        let a: [Float] = [1.0, 0.0, 0.0, 0.0]
        let b: [Float] = [1.0, 0.0, 0.0, 0.0]
        let c: [Float] = [0.0, 1.0, 0.0, 0.0]

        let packed = VectorMath.pack(a)
        let unpacked = VectorMath.unpack(packed)
        #expect(unpacked == a)

        let sameScore = VectorMath.cosineSimilarity(a, b)
        let orthoScore = VectorMath.cosineSimilarity(a, c)
        #expect(abs(sameScore - 1.0) < 0.0001)
        #expect(abs(orthoScore) < 0.0001)
    }

    @Test("TextChunker splits long text with overlap")
    func textChunkerSplitsWithOverlap() {
        let paragraph = String(repeating: "SwiftData SQLite vector search. ", count: 30)
        let chunks = TextChunker.chunk(paragraph, maxCharacters: 250, overlap: 40)
        #expect(chunks.count >= 3)
        #expect(chunks.allSatisfy { $0.count <= 250 })
    }

    @Test("RetrievalEngine ranks chunks by cosine similarity")
    @MainActor
    func retrievalEngineRanking() throws {
        let container = try DatabaseStore.makeContainer(inMemory: true)
        let context = container.mainContext

        let project = Project(name: "RAG Project")
        context.insert(project)

        let doc = KnowledgeDocument(filename: "spec.md", chunkCount: 2, embeddingModel: "nomic-embed-text", project: project)
        context.insert(doc)

        let chunkHigh = KnowledgeChunk(
            projectID: project.id,
            documentName: "spec.md",
            chunkIndex: 0,
            content: "Ollama runs LLMs locally on Apple Silicon.",
            embeddingData: VectorMath.pack([0.95, 0.05, 0.0]),
            embeddingDimension: 3,
            document: doc
        )
        let chunkLow = KnowledgeChunk(
            projectID: project.id,
            documentName: "spec.md",
            chunkIndex: 1,
            content: "Unrelated cooking recipe.",
            embeddingData: VectorMath.pack([0.0, 0.0, 1.0]),
            embeddingDimension: 3,
            document: doc
        )
        context.insert(chunkHigh)
        context.insert(chunkLow)
        try context.save()

        let ranked = RetrievalEngine.rankChunks(
            queryEmbedding: [1.0, 0.0, 0.0],
            chunks: [chunkLow, chunkHigh],
            topK: 2,
            minScore: 0.1
        )
        #expect(ranked.count == 1)
        #expect(ranked.first?.documentName == "spec.md")
        #expect(ranked.first?.chunkIndex == 0)
        #expect((ranked.first?.score ?? 0) > 0.9)
    }

    @Test("ToolRegistry reads/searches project files and blocks path traversal")
    func toolRegistryFileOperationsAndSecurity() async throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("boyboy-tool-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let noteURL = tmpDir.appendingPathComponent("notes.md")
        try "Boyboy runs local Ollama models fast.".write(to: noteURL, atomically: true, encoding: .utf8)

        let ctx = ToolExecutionContext(projectFolderPath: tmpDir.path)

        let listResult = await ToolRegistry.execute(
            call: OllamaToolCall(function: .init(name: "list_project_files", arguments: [:])),
            context: ctx
        )
        #expect(listResult.contains("notes.md"))

        let readResult = await ToolRegistry.execute(
            call: OllamaToolCall(function: .init(name: "read_file", arguments: ["path": .string("notes.md")])),
            context: ctx
        )
        #expect(readResult.contains("local Ollama models"))

        let searchResult = await ToolRegistry.execute(
            call: OllamaToolCall(function: .init(name: "search_files", arguments: ["query": .string("ollama")])),
            context: ctx
        )
        #expect(searchResult.contains("notes.md:1:"))

        // Path traversal must be blocked
        let escapeResult = await ToolRegistry.execute(
            call: OllamaToolCall(function: .init(name: "read_file", arguments: ["path": .string("../../etc/passwd")])),
            context: ctx
        )
        #expect(escapeResult.contains("escapes the linked project folder"))
    }

    @Test("MarkdownBlockParser parses headings, bullets, numbered items, quotes, and code blocks")
    func markdownBlockParser() {
        let md = """
        ## Core Identity & Mission
        - First bullet item
        1. First numbered item
        > A blockquote line
        ```swift
        let x = 1
        ```
        """
        let blocks = MarkdownBlockParser.parse(md)
        #expect(blocks.count == 5)
        #expect(blocks[0] == .heading(level: 2, text: "Core Identity & Mission"))
        #expect(blocks[1] == .bulletItem(indent: 0, text: "First bullet item"))
        #expect(blocks[2] == .numberedItem(indent: 0, number: "1", text: "First numbered item"))
        #expect(blocks[3] == .blockquote("A blockquote line"))
        #expect(blocks[4] == .code(language: "swift", code: "let x = 1"))
    }

    @Test("CodeSyntaxHighlighter preserves code text and produces styled runs")
    func codeSyntaxHighlighterRuns() {
        let snippet = """
        // Greet user
        func greet(name: String) -> String {
            return "Hello, " + name
        }
        """
        let highlighted = CodeSyntaxHighlighter.highlight(code: snippet, language: "swift")
        #expect(String(highlighted.characters) == snippet)
        #expect(highlighted.runs.count > 3)
    }

    @Test("ToolRegistry parses DuckDuckGo HTML results and decodes redirect URLs")
    func duckDuckGoHTMLParsing() {
        let sampleHTML = """
        <div class="result">
          <a rel="nofollow" class="result__a" href="//duckduckgo.com/l/?uddg=https%3A%2F%2Follama.com%2Fdocs&amp;rut=abc">Ollama <b>Documentation</b></a>
          <a class="result__snippet" href="#">Run large language models locally on macOS.</a>
        </div>
        """
        let results = ToolRegistry.parseDuckDuckGoHTML(sampleHTML, maxResults: 5)
        #expect(results.count == 1)
        #expect(results.first?.title == "Ollama Documentation")
        #expect(results.first?.url == "https://ollama.com/docs")
        #expect(results.first?.snippet == "Run large language models locally on macOS.")
    }

    @Test("NotificationPreferences filters event kinds accurately")
    func notificationPreferencesFiltering() {
        let disabled = NotificationPreferences(
            enabled: false,
            onlyWhenInBackground: true,
            onPermissionNeeded: true,
            onMessageAnswered: true,
            onTaskCompleted: true,
            sound: .glass
        )
        #expect(!disabled.allows(.permissionNeeded))
        #expect(!disabled.allows(.messageAnswered))
        #expect(!disabled.allows(.taskCompleted))

        let selective = NotificationPreferences(
            enabled: true,
            onlyWhenInBackground: true,
            onPermissionNeeded: true,
            onMessageAnswered: false,
            onTaskCompleted: true,
            sound: .hero
        )
        #expect(selective.allows(.permissionNeeded))
        #expect(!selective.allows(.messageAnswered))
        #expect(selective.allows(.taskCompleted))
    }

    @Test("ToolRegistry list_directory, find_files, and write_file work with spaces in filenames")
    func toolRegistryAgentTools() async throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("boyboy-agent-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let ctx = ToolExecutionContext(projectFolderPath: tmpDir.path)

        let writeResult = await ToolRegistry.execute(
            call: OllamaToolCall(function: .init(
                name: "write_file",
                arguments: [
                    "path": .string("\(tmpDir.path)/AppIcon.appiconset/Contents.json"),
                    "content": .string("{\"images\":[]}")
                ]
            )),
            context: ctx
        )
        #expect(writeResult.contains("Successfully wrote"))

        let listResult = await ToolRegistry.execute(
            call: OllamaToolCall(function: .init(
                name: "list_directory",
                arguments: ["path": .string(tmpDir.path)]
            )),
            context: ctx
        )
        #expect(listResult.contains("AppIcon.appiconset"))

        let findResult = await ToolRegistry.execute(
            call: OllamaToolCall(function: .init(
                name: "find_files",
                arguments: ["query": .string("Contents.json"), "directory": .string(tmpDir.path)]
            )),
            context: ctx
        )
        #expect(findResult.contains("AppIcon.appiconset/Contents.json"))

        let copyResult = await ToolRegistry.execute(
            call: OllamaToolCall(function: .init(
                name: "copy_file",
                arguments: [
                    "source_path": .string("\(tmpDir.path)/AppIcon.appiconset/Contents.json"),
                    "destination_path": .string("\(tmpDir.path)/copied with spaces.json")
                ]
            )),
            context: ctx
        )
        #expect(copyResult.contains("Successfully copied"))
        #expect(FileManager.default.fileExists(atPath: "\(tmpDir.path)/copied with spaces.json"))
    }

    @Test("ToolRegistry create_file creates new files and protects existing files unless overwrite is true")
    func toolRegistryCreateFile() async throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("boyboy-create-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let ctx = ToolExecutionContext(projectFolderPath: tmpDir.path)
        let targetPath = "\(tmpDir.path)/nested/hello.swift"

        let created = await ToolRegistry.execute(
            call: OllamaToolCall(function: .init(
                name: "create_file",
                arguments: ["path": .string(targetPath), "content": .string("print(\"hi\")")]
            )),
            context: ctx
        )
        #expect(created.contains("Successfully created file"))

        let blocked = await ToolRegistry.execute(
            call: OllamaToolCall(function: .init(
                name: "create_file",
                arguments: ["path": .string(targetPath), "content": .string("new")]
            )),
            context: ctx
        )
        #expect(blocked.contains("File already exists"))

        let overwritten = await ToolRegistry.execute(
            call: OllamaToolCall(function: .init(
                name: "create_file",
                arguments: ["path": .string(targetPath), "content": .string("updated"), "overwrite": .bool(true)]
            )),
            context: ctx
        )
        #expect(overwritten.contains("Successfully created file"))
        let content = try String(contentsOfFile: targetPath, encoding: .utf8)
        #expect(content == "updated")
    }

    @Test("CustomizationManager parses frontmatter, prioritizes project over global, and builds skill/rule prompts")
    func customizationManagerSkillsAndRules() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("boyboy-cust-test-\(UUID().uuidString)", isDirectory: true)
        let globalRules = root.appendingPathComponent("global-rules", isDirectory: true)
        let globalSkills = root.appendingPathComponent("global-skills/swift-review", isDirectory: true)
        let projectDir = root.appendingPathComponent("my-project", isDirectory: true)
        let projectRules = projectDir.appendingPathComponent(".boyboy/rules", isDirectory: true)

        try FileManager.default.createDirectory(at: globalRules, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: globalSkills, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: projectRules, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        try """
        ---
        name: style
        description: Global style rule
        activation: always
        ---
        Global version
        """.write(to: globalRules.appendingPathComponent("style.md"), atomically: true, encoding: .utf8)

        try """
        ---
        name: style
        description: Project style override
        activation: always
        ---
        Project override version
        """.write(to: projectRules.appendingPathComponent("style.md"), atomically: true, encoding: .utf8)

        try """
        ---
        name: swift-review
        description: Reviews Swift 6 concurrency
        ---
        Check Sendable conformance and MainActor isolation.
        """.write(to: globalSkills.appendingPathComponent("SKILL.md"), atomically: true, encoding: .utf8)

        let rules = CustomizationManager.loadRules(projectFolderPath: projectDir.path, globalDirectory: globalRules)
        #expect(rules.count == 1)
        #expect(rules.first?.scope == .project)
        #expect(rules.first?.body == "Project override version")

        let skills = CustomizationManager.loadSkills(
            projectFolderPath: projectDir.path,
            globalDirectory: root.appendingPathComponent("global-skills"),
            includeBuiltIn: false
        )
        #expect(skills.count == 1)
        #expect(skills.first?.name == "swift-review")

        // Progressive index when not invoked
        let promptNormal = CustomizationManager.buildCustomizationPrompt(
            rules: rules,
            skills: skills,
            disabledIDs: [],
            userMessage: "Help me refactor this."
        )
        #expect(promptNormal.contains("Project override version"))
        #expect(promptNormal.contains("<available_skills>"))
        #expect(promptNormal.contains("swift-review"))

        // Direct slash invocation loads full skill body
        let promptSlash = CustomizationManager.buildCustomizationPrompt(
            rules: rules,
            skills: skills,
            disabledIDs: [],
            userMessage: "/swift-review check AppState.swift"
        )
        #expect(promptSlash.contains("<active_skills>"))
        #expect(promptSlash.contains("Check Sendable conformance"))
    }

    @Test("Built-in skills load automatically and can be overridden by Global skills")
    func builtInSkillsAndOverride() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("boyboy-builtin-test-\(UUID().uuidString)", isDirectory: true)
        let globalSkills = root.appendingPathComponent("global-skills", isDirectory: true)
        try FileManager.default.createDirectory(at: globalSkills, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let defaults = CustomizationManager.loadSkills(projectFolderPath: nil, globalDirectory: globalSkills)
        let names = Set(defaults.map(\.name))
        #expect(names.contains("automation"))
        #expect(names.contains("document-deliverables"))
        #expect(names.contains("generative-ui"))
        #expect(names.contains("tailwindcss-development"))

        // Override tailwindcss-development globally
        let overrideDir = globalSkills.appendingPathComponent("tailwindcss-development", isDirectory: true)
        try FileManager.default.createDirectory(at: overrideDir, withIntermediateDirectories: true)
        try """
        ---
        name: tailwindcss-development
        description: Custom Tailwind override
        ---
        Custom Tailwind body
        """.write(to: overrideDir.appendingPathComponent("SKILL.md"), atomically: true, encoding: .utf8)

        let overridden = CustomizationManager.loadSkills(projectFolderPath: nil, globalDirectory: globalSkills)
        let tw = overridden.first(where: { $0.name == "tailwindcss-development" })
        #expect(tw?.scope == .global)
        #expect(tw?.body == "Custom Tailwind body")
    }

    @Test("ToolRegistry create_pdf generates a valid readable PDF file natively on macOS")
    func toolRegistryCreatePDF() async throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("boyboy-pdf-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let ctx = ToolExecutionContext(projectFolderPath: tmpDir.path)
        let pdfPath = "\(tmpDir.path)/nigeria.pdf"

        let result = await ToolRegistry.execute(
            call: OllamaToolCall(function: .init(
                name: "create_pdf",
                arguments: [
                    "path": .string(pdfPath),
                    "title": .string("Nigeria Overview"),
                    "content": .string("""
                    ## Geography & Culture

                    Nigeria is the most populous country in **Africa**.

                    | S/NO | OFFENCE | PENALTY | DESCRIPTION |
                    |---|---|---|---|
                    | **1** | DANGEROUS DRIVING (DGD) | 10 points, ₦50,000 fine | Dangerous or reckless driving practices endangering public safety |
                    | **2** | CAUTION SIGN VIOLATION (CSV) | 3 points, ₦3,000 fine | Failure to observe caution sign protocols |

                    ## Continuation Section (No Separator)

                    | 03 | OVERLOADING | 10 points, ₠₹10,000 fine | Exceeding weight limits |
                    | 04 | SEAT BELT | 5 points, ₦2,000 fine | Failure to wear seat belts |

                    - Capital: Abuja
                    - Largest city: Lagos
                    """)
                ]
            )),
            context: ctx
        )

        #expect(result.contains("Successfully created PDF"))
        #expect(FileManager.default.fileExists(atPath: pdfPath))
        let extracted = DocumentExtractor.extractText(from: URL(fileURLWithPath: pdfPath)) ?? ""
        #expect(extracted.contains("Nigeria"))
        #expect(extracted.contains("Abuja"))
        #expect(extracted.contains("DANGEROUS DRIVING"))
        #expect(extracted.contains("OVERLOADING"))
        #expect(!extracted.contains("**1**"))
        #expect(!extracted.contains("| 03 |"))
        #expect(!extracted.contains("₠₹"))
    }

    @Test("ToolRegistry creates real .docx, .xlsx (with live formulas), and .pptx files natively")
    func toolRegistryOfficeDeliverables() async throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("boyboy-office-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let ctx = ToolExecutionContext(projectFolderPath: tmpDir.path)

        // 1. Word (.docx)
        let docxPath = "\(tmpDir.path)/report.docx"
        let docxResult = await ToolRegistry.execute(
            call: OllamaToolCall(function: .init(
                name: "create_docx",
                arguments: [
                    "path": .string(docxPath),
                    "title": .string("Q4 Report"),
                    "content": .string("## Summary\n\nRevenue grew **24%** year over year.\n\n- Strong macOS adoption")
                ]
            )),
            context: ctx
        )
        #expect(docxResult.contains("Successfully created Word document"))
        #expect(FileManager.default.fileExists(atPath: docxPath))

        // 2. Excel (.xlsx) with live formula
        let xlsxPath = "\(tmpDir.path)/budget.xlsx"
        let xlsxResult = await ToolRegistry.execute(
            call: OllamaToolCall(function: .init(
                name: "create_xlsx",
                arguments: [
                    "path": .string(xlsxPath),
                    "sheet_name": .string("Budget"),
                    "csv_data": .string("Category,Amount\nHosting,120\nDesign,380\nTotal,=SUM(B2:B3)")
                ]
            )),
            context: ctx
        )
        #expect(xlsxResult.contains("Successfully created Excel workbook"))
        #expect(FileManager.default.fileExists(atPath: xlsxPath))

        // 3. PowerPoint (.pptx)
        let pptxPath = "\(tmpDir.path)/deck.pptx"
        let pptxResult = await ToolRegistry.execute(
            call: OllamaToolCall(function: .init(
                name: "create_pptx",
                arguments: [
                    "path": .string(pptxPath),
                    "title": .string("Boyboy Pitch"),
                    "slides_markdown": .string("# Boyboy\nLocal AI Workspace for Mac\n---\n## Why Local?\n- Private by default\n- Zero monthly fees\n---\n## Architecture\n- Swift 6 & SwiftUI\n- Native Ollama streaming")
                ]
            )),
            context: ctx
        )
        #expect(pptxResult.contains("Successfully created PowerPoint presentation"))
        #expect(pptxResult.contains("3 slide(s)"))
        #expect(FileManager.default.fileExists(atPath: pptxPath))
    }

    @Test("LocalFilePathExtractor finds existing local file paths and ignores missing ones")
    func localFilePathExtractor() throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("boyboy-path-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let pdfURL = tmpDir.appendingPathComponent("FRSC_Offence_Sheet.pdf")
        try Data("pdf".utf8).write(to: pdfURL)

        let text = """
        Done!
        PDF Location: \(pdfURL.path)
        Missing file: /tmp/does-not-exist-999999.pdf
        """

        let found = LocalFilePathExtractor.extractExistingFiles(from: text)
        #expect(found.count == 1)
        #expect(found.first?.lastPathComponent == "FRSC_Offence_Sheet.pdf")
    }
}
