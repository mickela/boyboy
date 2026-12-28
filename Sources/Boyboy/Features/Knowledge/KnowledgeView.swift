import AppKit
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

public struct KnowledgeView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.modelContext) private var modelContext

    @Query(sort: \Project.createdAt) private var projects: [Project]

    @State private var selectedProjectID: UUID?
    @State private var showFileImporter = false
    @State private var isIndexing = false
    @State private var indexProgressText = ""
    @State private var indexProgressFraction: Double = 0
    @State private var indexTask: Task<Void, Never>?

    // Semantic Search Playground
    @State private var testQuery = ""
    @State private var isSearching = false
    @State private var searchResults: [RetrievedChunk] = []
    @State private var searchError: String?

    public init() {}

    private var selectedProject: Project? {
        if let id = selectedProjectID {
            return projects.first(where: { $0.id == id })
        }
        return projects.first
    }

    private var hasEmbeddingModelInstalled: Bool {
        appState.installedModels.contains { $0.name.hasPrefix(appState.defaultEmbeddingModel) }
    }

    public var body: some View {
        @Bindable var state = appState

        VStack(spacing: 0) {
            // Header
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Project Knowledge (Local RAG)")
                        .font(.title2.weight(.semibold))
                    Text("Index local PDFs, Markdown, and code into SQLite using Ollama embeddings + vDSP vector search.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if !projects.isEmpty {
                    Picker("Project", selection: Binding(
                        get: { selectedProject?.id ?? projects.first?.id },
                        set: { selectedProjectID = $0 }
                    )) {
                        ForEach(projects) { project in
                            Text(project.name).tag(Optional(project.id))
                        }
                    }
                    .frame(width: 180)
                }
            }
            .padding(20)

            Divider().opacity(0.4)

            if let project = selectedProject {
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        ragConfigCard(project: project, embeddingModel: $state.defaultEmbeddingModel)
                        indexActionsCard(project: project)
                        indexedDocumentsSection(project: project)
                        semanticSearchCard(project: project)
                    }
                    .padding(20)
                }
            } else {
                ContentUnavailableView(
                    "No Projects",
                    systemImage: "folder",
                    description: Text("Create a project in the sidebar to start indexing local knowledge.")
                )
            }
        }
        .onAppear {
            if selectedProjectID == nil {
                selectedProjectID = projects.first?.id
            }
        }
        .fileImporter(
            isPresented: $showFileImporter,
            allowedContentTypes: [.pdf, .plainText, .sourceCode, .json, .data],
            allowsMultipleSelection: true
        ) { result in
            if case .success(let urls) = result, let project = selectedProject {
                startIndexing(urls: urls, project: project)
            }
        }
    }

    // MARK: - Config Card

    private func ragConfigCard(project: Project, embeddingModel: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Toggle("Enable RAG in \"\(project.name)\" conversations", isOn: Binding(
                    get: { project.ragEnabled },
                    set: {
                        project.ragEnabled = $0
                        try? modelContext.save()
                    }
                ))
                .font(.headline)

                Spacer()

                Stepper("Top \(project.ragTopK) chunks", value: Binding(
                    get: { project.ragTopK },
                    set: {
                        project.ragTopK = $0
                        try? modelContext.save()
                    }
                ), in: 1...12)
                .font(.caption)
            }

            HStack(spacing: 12) {
                Text("Embedding Model:")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                TextField("nomic-embed-text", text: embeddingModel)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 210)

                if !appState.installedModels.isEmpty {
                    Menu("Pick Installed") {
                        ForEach(appState.installedModels) { model in
                            Button(model.name) {
                                appState.defaultEmbeddingModel = model.name
                            }
                        }
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                }

                Spacer()

                if !hasEmbeddingModelInstalled && appState.pullingModelName == nil {
                    Button {
                        appState.defaultEmbeddingModel = "nomic-embed-text"
                        appState.pullModel(name: "nomic-embed-text")
                    } label: {
                        Label("Pull nomic-embed-text", systemImage: "arrow.down.circle")
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                } else if let pulling = appState.pullingModelName {
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.small)
                        Text("Pulling \(pulling)...")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .padding(14)
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 12))
    }

    // MARK: - Indexing Actions

    private func indexActionsCard(project: Project) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Button {
                    showFileImporter = true
                } label: {
                    Label("Add Files (PDF, MD, Code)", systemImage: "doc.badge.plus")
                }
                .buttonStyle(.borderedProminent)
                .disabled(isIndexing)

                Button {
                    chooseAndIndexFolder(for: project)
                } label: {
                    Label("Link & Index Folder", systemImage: "folder.badge.plus")
                }
                .buttonStyle(.bordered)
                .disabled(isIndexing)

                if let folderPath = project.folderPath, !folderPath.isEmpty {
                    Button {
                        let url = URL(fileURLWithPath: folderPath)
                        let files = DocumentExtractor.discoverIndexableFiles(in: url)
                        startIndexing(urls: files, project: project)
                    } label: {
                        Label("Re-index Folder", systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(.bordered)
                    .disabled(isIndexing)
                }

                Spacer()

                if isIndexing {
                    Button("Cancel", role: .destructive) {
                        indexTask?.cancel()
                        isIndexing = false
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }

            if let folderPath = project.folderPath, !folderPath.isEmpty {
                HStack(spacing: 6) {
                    Image(systemName: "folder.fill")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text("Linked Folder: \(folderPath)")
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }

            if isIndexing {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(indexProgressText)
                            .font(.caption)
                        Spacer()
                        Text("\(Int(indexProgressFraction * 100))%")
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                    }
                    ProgressView(value: indexProgressFraction)
                }
                .padding(10)
                .background(Color.accentColor.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
            }
        }
        .padding(14)
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 12))
    }

    // MARK: - Indexed Documents List

    private func indexedDocumentsSection(project: Project) -> some View {
        let docs = project.knowledgeDocuments.sorted { $0.indexedAt > $1.indexedAt }
        let totalChunks = docs.reduce(0) { $0 + $1.chunkCount }

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Indexed Documents (\(docs.count) files • \(totalChunks) chunks)")
                    .font(.headline)
                Spacer()
                if !docs.isEmpty {
                    Button("Clear All", role: .destructive) {
                        for doc in docs {
                            modelContext.delete(doc)
                        }
                        try? modelContext.save()
                    }
                    .buttonStyle(.borderless)
                    .font(.caption)
                }
            }

            if docs.isEmpty {
                Text("No documents indexed for \"\(project.name)\" yet. Add PDFs, Markdown, or link a code folder above.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 8)
            } else {
                ForEach(docs) { doc in
                    HStack(spacing: 12) {
                        Image(systemName: doc.filename.lowercased().hasSuffix(".pdf") ? "doc.richtext" : "doc.text")
                            .foregroundStyle(Color.accentColor)
                            .frame(width: 22)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(doc.filename)
                                .font(.subheadline.weight(.medium))
                            HStack(spacing: 8) {
                                Text("\(doc.chunkCount) chunks")
                                Text("• \(doc.formattedSize)")
                                Text("• \(doc.embeddingModel)")
                                Text("• \(doc.indexedAt.formatted(date: .abbreviated, time: .shortened))")
                            }
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        }

                        Spacer()

                        Button(role: .destructive) {
                            modelContext.delete(doc)
                            try? modelContext.save()
                        } label: {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(.borderless)
                    }
                    .padding(10)
                    .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 9))
                }
            }
        }
    }

    // MARK: - Semantic Search Test Playground

    private func semanticSearchCard(project: Project) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Test Vector Retrieval")
                .font(.headline)

            HStack(spacing: 10) {
                TextField("Ask a test query to inspect matching chunks & similarity scores...", text: $testQuery)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { runTestSearch(project: project) }

                Button {
                    runTestSearch(project: project)
                } label: {
                    if isSearching {
                        ProgressView().controlSize(.small)
                    } else {
                        Label("Search", systemImage: "magnifyingglass")
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(testQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || project.knowledgeDocuments.isEmpty || isSearching)
            }

            if let searchError {
                Text(searchError)
                    .font(.caption)
                    .foregroundStyle(.red)
            }

            if !searchResults.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(searchResults) { chunk in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text("\(chunk.documentName) • chunk #\(chunk.chunkIndex + 1)")
                                    .font(.caption.weight(.semibold))
                                Spacer()
                                Text(String(format: "%.1f%% match", chunk.score * 100))
                                    .font(.caption.monospaced())
                                    .foregroundStyle(.green)
                            }
                            Text(chunk.content)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(4)
                        }
                        .padding(10)
                        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
                    }
                }
            }
        }
        .padding(14)
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 12))
    }

    // MARK: - Helpers

    private func chooseAndIndexFolder(for project: Project) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Link & Index"

        if panel.runModal() == .OK, let folderURL = panel.url {
            project.folderPath = folderURL.path
            try? modelContext.save()
            let files = DocumentExtractor.discoverIndexableFiles(in: folderURL)
            if files.isEmpty {
                appState.activeErrorBanner = "No supported text/PDF/code files found in \(folderURL.lastPathComponent)."
            } else {
                startIndexing(urls: files, project: project)
            }
        }
    }

    private func startIndexing(urls: [URL], project: Project) {
        guard !urls.isEmpty else { return }
        indexTask?.cancel()
        isIndexing = true
        indexProgressFraction = 0
        indexProgressText = "Preparing \(urls.count) file(s)..."

        let model = appState.defaultEmbeddingModel
        let client = appState.ollamaClient

        indexTask = Task {
            do {
                let indexed = try await RetrievalEngine.indexFiles(
                    urls: urls,
                    project: project,
                    embeddingModel: model,
                    ollamaClient: client,
                    context: modelContext
                ) { progress in
                    indexProgressText = "Indexing \(progress.currentFile) (\(progress.completedFiles)/\(progress.totalFiles))"
                    if progress.totalFiles > 0 {
                        indexProgressFraction = Double(progress.completedFiles) / Double(progress.totalFiles)
                    }
                }
                if indexed > 0 {
                    NotificationService.shared.notify(
                        kind: .taskCompleted,
                        title: "Indexing Complete",
                        body: "Indexed \(indexed) file(s) into \"\(project.name)\" knowledge.",
                        preferences: appState.notificationPreferences
                    )
                }
            } catch {
                if !Task.isCancelled {
                    appState.activeErrorBanner = "Indexing failed: \(error.localizedDescription)"
                }
            }
            isIndexing = false
        }
    }

    private func runTestSearch(project: Project) {
        let query = testQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return }
        isSearching = true
        searchError = nil

        let model = appState.defaultEmbeddingModel
        let client = appState.ollamaClient

        Task {
            do {
                searchResults = try await RetrievalEngine.retrieve(
                    query: query,
                    project: project,
                    embeddingModel: model,
                    ollamaClient: client,
                    context: modelContext
                )
                if searchResults.isEmpty {
                    searchError = "No matching chunks above similarity threshold."
                }
            } catch {
                searchError = error.localizedDescription
            }
            isSearching = false
        }
    }
}
