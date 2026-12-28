import Foundation
import SwiftData
import SwiftUI

public enum SidebarSection: Hashable, Sendable {
    case chat
    case knowledge
    case automations
    case models
    case presets
    case settings
}

public enum AppAppearance: String, CaseIterable, Identifiable, Sendable {
    case dark = "Dark"
    case system = "System"
    case light = "Light"

    public var id: String { rawValue }

    public var colorScheme: ColorScheme? {
        switch self {
        case .dark: return .dark
        case .light: return .light
        case .system: return nil
        }
    }
}

public enum ConnectionStatus: Equatable, Sendable {
    case unknown
    case checking
    case connected(version: String)
    case disconnected(reason: String)

    public var isConnected: Bool {
        if case .connected = self { return true }
        return false
    }
}

@MainActor
@Observable
public final class AppState {
    // Persisted Preferences
    public var ollamaBaseURL: String {
        didSet {
            UserDefaults.standard.set(ollamaBaseURL, forKey: "boyboy.ollamaBaseURL")
            let newURL = ollamaBaseURL
            Task { await ollamaClient.updateBaseURL(newURL) }
        }
    }

    public var defaultModel: String {
        didSet {
            UserDefaults.standard.set(defaultModel, forKey: "boyboy.defaultModel")
        }
    }

    public var defaultEmbeddingModel: String {
        didSet {
            UserDefaults.standard.set(defaultEmbeddingModel, forKey: "boyboy.defaultEmbeddingModel")
        }
    }

    public var appearance: AppAppearance {
        didSet {
            UserDefaults.standard.set(appearance.rawValue, forKey: "boyboy.appearance")
        }
    }

    // Navigation & Layout
    public var selectedSection: SidebarSection = .chat
    public var selectedConversationID: UUID?
    public var showInspector: Bool = false
    public var isCompareMode: Bool = false
    public var searchText: String = ""

    // Ollama Runtime State
    public let ollamaClient: OllamaClient
    public var connectionStatus: ConnectionStatus = .unknown
    public var installedModels: [OllamaModelInfo] = []
    public var runningModels: [OllamaRunningModel] = []
    public var activeErrorBanner: String?

    // Model Pull State
    public var pullingModelName: String?
    public var pullStatusText: String = ""
    public var pullProgress: Double?
    private var pullTask: Task<Void, Never>?

    // Streaming Tasks per Conversation
    public var streamingConversationIDs: Set<UUID> = []
    public var lastRetrievedChunksByConversation: [UUID: [RetrievedChunk]] = [:]
    private var activeTasks: [UUID: Task<Void, Never>] = [:]

    public init() {
        let savedURL = UserDefaults.standard.string(forKey: "boyboy.ollamaBaseURL") ?? "http://localhost:11434"
        let savedModel = UserDefaults.standard.string(forKey: "boyboy.defaultModel") ?? ""
        let savedEmbeddingModel = UserDefaults.standard.string(forKey: "boyboy.defaultEmbeddingModel") ?? "nomic-embed-text"
        let savedAppearance = UserDefaults.standard.string(forKey: "boyboy.appearance")
            .flatMap(AppAppearance.init(rawValue:)) ?? .dark

        self.ollamaBaseURL = savedURL
        self.defaultModel = savedModel
        self.defaultEmbeddingModel = savedEmbeddingModel
        self.appearance = savedAppearance
        self.ollamaClient = OllamaClient(baseURLString: savedURL)
    }

    // MARK: - Ollama Discovery

    public func refreshOllama() async {
        connectionStatus = .checking
        do {
            async let versionTask = ollamaClient.fetchVersion()
            async let modelsTask = ollamaClient.listModels()
            async let runningTask = ollamaClient.listRunningModels()

            let (version, models, running) = try await (versionTask, modelsTask, runningTask)
            self.installedModels = models
            self.runningModels = running
            self.connectionStatus = .connected(version: version)

            if defaultModel.isEmpty, let first = models.first?.name {
                defaultModel = first
            }

            // Auto-detect an installed embedding model if current default isn't installed
            let embeddingHints = ["embed", "nomic", "mxbai", "bge", "minilm", "arctic"]
            let installedNames = models.map(\.name)
            if !installedNames.contains(where: { $0.hasPrefix(defaultEmbeddingModel) }),
               let detected = installedNames.first(where: { name in
                   let lower = name.lowercased()
                   return embeddingHints.contains(where: { lower.contains($0) })
               }) {
                defaultEmbeddingModel = detected
            }
        } catch {
            self.connectionStatus = .disconnected(reason: error.localizedDescription)
        }
    }

    public func refreshRunningModels() async {
        if let running = try? await ollamaClient.listRunningModels() {
            self.runningModels = running
        }
    }

    // MARK: - Conversation Management

    @discardableResult
    public func createConversation(in project: Project? = nil, context: ModelContext) -> Conversation {
        let targetProject: Project?
        if let project {
            targetProject = project
        } else {
            let descriptor = FetchDescriptor<Project>(sortBy: [SortDescriptor(\.createdAt)])
            targetProject = (try? context.fetch(descriptor))?.first
        }

        let model = targetProject?.defaultModel ?? (defaultModel.isEmpty ? (installedModels.first?.name ?? "") : defaultModel)
        let conversation = Conversation(
            title: "New Conversation",
            modelName: model,
            systemPrompt: targetProject?.systemPrompt ?? "",
            project: targetProject
        )
        context.insert(conversation)
        targetProject?.updatedAt = .now
        try? context.save()

        selectedConversationID = conversation.id
        selectedSection = .chat
        isCompareMode = false
        return conversation
    }

    public func deleteConversation(_ conversation: Conversation, context: ModelContext) {
        stopStreaming(conversationID: conversation.id)
        if selectedConversationID == conversation.id {
            selectedConversationID = nil
        }
        context.delete(conversation)
        try? context.save()
    }

    // MARK: - Chat Streaming Engine

    public func isStreaming(_ conversationID: UUID) -> Bool {
        streamingConversationIDs.contains(conversationID)
    }

    public func stopStreaming(conversationID: UUID) {
        activeTasks[conversationID]?.cancel()
        activeTasks[conversationID] = nil
        streamingConversationIDs.remove(conversationID)
    }

    public func sendMessage(
        text: String,
        attachments: [MessageAttachment] = [],
        in conversation: Conversation,
        context: ModelContext
    ) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty || !attachments.isEmpty else { return }
        guard !conversation.modelName.isEmpty else {
            activeErrorBanner = "Please select an installed Ollama model first."
            return
        }

        stopStreaming(conversationID: conversation.id)

        let parentID = conversation.activeBranchMessages().last?.id
        let userMessage = Message(
            role: .user,
            content: trimmed,
            parentID: parentID,
            attachments: attachments,
            conversation: conversation
        )
        context.insert(userMessage)
        conversation.activeLeafID = userMessage.id
        conversation.updatedAt = .now
        conversation.project?.updatedAt = .now

        if conversation.title == "New Conversation", !trimmed.isEmpty {
            let firstLine = trimmed.components(separatedBy: .newlines).first ?? trimmed
            conversation.title = String(firstLine.prefix(48))
        }

        try? context.save()
        generateAssistantReply(after: userMessage, in: conversation, context: context)
    }

    public func editAndResend(
        message: Message,
        newContent: String,
        in conversation: Conversation,
        context: ModelContext
    ) {
        let trimmed = newContent.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        stopStreaming(conversationID: conversation.id)

        // Create a sibling branch at the same parentID so history is preserved
        let branchedUserMessage = Message(
            role: .user,
            content: trimmed,
            parentID: message.parentID,
            attachments: message.attachments,
            conversation: conversation
        )
        context.insert(branchedUserMessage)
        conversation.activeLeafID = branchedUserMessage.id
        conversation.updatedAt = .now
        try? context.save()

        generateAssistantReply(after: branchedUserMessage, in: conversation, context: context)
    }

    public func regenerate(
        assistantMessage: Message,
        in conversation: Conversation,
        context: ModelContext
    ) {
        guard let parentID = assistantMessage.parentID,
              let parentMessage = conversation.messages.first(where: { $0.id == parentID }) else {
            return
        }
        stopStreaming(conversationID: conversation.id)
        conversation.activeLeafID = parentMessage.id
        try? context.save()
        generateAssistantReply(after: parentMessage, in: conversation, context: context)
    }

    private func generateAssistantReply(
        after userMessage: Message,
        in conversation: Conversation,
        context: ModelContext
    ) {
        let modelName = conversation.modelName.isEmpty ? defaultModel : conversation.modelName
        guard !modelName.isEmpty else {
            activeErrorBanner = "No Ollama model selected."
            return
        }

        let assistantMessage = Message(
            role: .assistant,
            content: "",
            thinkingContent: "",
            parentID: userMessage.id,
            modelName: modelName,
            conversation: conversation
        )
        context.insert(assistantMessage)
        conversation.activeLeafID = assistantMessage.id
        try? context.save()

        // Build payload from active branch up to userMessage
        let branch = conversation.activeBranchMessages().filter { $0.id != assistantMessage.id }
        var payloads: [OllamaChatMessagePayload] = []

        let effectiveSystem = conversation.systemPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        if !effectiveSystem.isEmpty {
            payloads.append(OllamaChatMessagePayload(role: "system", content: effectiveSystem))
        }

        for msg in branch {
            var content = msg.content
            var imageB64: [String] = []
            for attachment in msg.attachments {
                if attachment.isImage {
                    imageB64.append(attachment.data.base64EncodedString())
                } else if let extracted = attachment.extractedText, !extracted.isEmpty {
                    content += "\n\n[Attached File: \(attachment.filename)]\n\(extracted)"
                }
            }
            payloads.append(
                OllamaChatMessagePayload(
                    role: msg.role.rawValue,
                    content: content,
                    images: imageB64.isEmpty ? nil : imageB64
                )
            )
        }

        let params = conversation.parameters
        let convID = conversation.id
        let queryText = userMessage.content
        let projectForRAG = conversation.project
        let embeddingModelForRAG = defaultEmbeddingModel
        streamingConversationIDs.insert(convID)

        let task = Task { [weak self] in
            guard let self else { return }
            var capturedRequestJSON = "{}"
            var didComplete = false
            var finalPayloads = payloads

            // Retrieve local Project Knowledge (RAG) if enabled and indexed
            if let project = projectForRAG,
               project.ragEnabled,
               !project.knowledgeDocuments.isEmpty,
               !queryText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                do {
                    let retrieved = try await RetrievalEngine.retrieve(
                        query: queryText,
                        project: project,
                        embeddingModel: embeddingModelForRAG,
                        ollamaClient: ollamaClient,
                        context: context
                    )
                    self.lastRetrievedChunksByConversation[convID] = retrieved
                    if !retrieved.isEmpty {
                        let ragBlock = RetrievalEngine.formatContextPrompt(chunks: retrieved)
                        if let first = finalPayloads.first, first.role == "system" {
                            finalPayloads[0] = OllamaChatMessagePayload(
                                role: "system",
                                content: first.content + "\n\n" + ragBlock
                            )
                        } else {
                            finalPayloads.insert(
                                OllamaChatMessagePayload(role: "system", content: ragBlock),
                                at: 0
                            )
                        }
                    }
                } catch {
                    self.lastRetrievedChunksByConversation[convID] = []
                    self.activeErrorBanner = "RAG retrieval skipped: \(error.localizedDescription)"
                }
            } else {
                self.lastRetrievedChunksByConversation[convID] = []
            }

            do {
                let stream = await ollamaClient.streamChat(
                    model: modelName,
                    messages: finalPayloads,
                    parameters: params
                )

                for try await event in stream {
                    switch event {
                    case .requestPrepared(let json):
                        capturedRequestJSON = json
                    case .thinking(let chunk):
                        assistantMessage.thinkingContent += chunk
                    case .token(let chunk):
                        assistantMessage.content += chunk
                    case .completed(let metrics, let statusCode):
                        didComplete = true
                        assistantMessage.promptTokens = metrics.promptTokens
                        assistantMessage.evalTokens = metrics.evalTokens
                        assistantMessage.tokensPerSecond = metrics.tokensPerSecond
                        assistantMessage.durationMs = metrics.durationMs
                        conversation.updatedAt = .now

                        let log = RequestLog(
                            endpoint: "/api/chat",
                            modelName: modelName,
                            requestJSON: capturedRequestJSON,
                            responsePreview: String(assistantMessage.content.prefix(500)),
                            statusCode: statusCode,
                            durationMs: metrics.durationMs,
                            promptTokens: metrics.promptTokens,
                            evalTokens: metrics.evalTokens,
                            tokensPerSecond: metrics.tokensPerSecond,
                            conversation: conversation
                        )
                        context.insert(log)
                    }
                }
            } catch {
                if !Task.isCancelled {
                    if assistantMessage.content.isEmpty {
                        assistantMessage.content = "Error: \(error.localizedDescription)"
                    } else {
                        assistantMessage.content += "\n\n[Stream interrupted: \(error.localizedDescription)]"
                    }
                    let log = RequestLog(
                        endpoint: "/api/chat",
                        modelName: modelName,
                        requestJSON: capturedRequestJSON,
                        responsePreview: error.localizedDescription,
                        statusCode: 0,
                        durationMs: 0,
                        conversation: conversation
                    )
                    context.insert(log)
                }
            }

            if !didComplete {
                conversation.updatedAt = .now
            }
            try? context.save()
            self.streamingConversationIDs.remove(convID)
            self.activeTasks[convID] = nil
            await self.refreshRunningModels()
        }

        activeTasks[convID] = task
    }

    // MARK: - Model Pull & Delete

    public func pullModel(name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        pullTask?.cancel()
        pullingModelName = trimmed
        pullStatusText = "Starting download..."
        pullProgress = nil

        pullTask = Task { [weak self] in
            guard let self else { return }
            do {
                let stream = await ollamaClient.pullModel(name: trimmed)
                for try await progress in stream {
                    self.pullStatusText = progress.status
                    self.pullProgress = progress.fractionCompleted
                }
                self.pullStatusText = "Completed"
                self.pullProgress = 1.0
                await self.refreshOllama()
                try? await Task.sleep(for: .seconds(1))
                self.pullingModelName = nil
                self.pullProgress = nil
            } catch {
                if !Task.isCancelled {
                    self.activeErrorBanner = "Failed to pull \(trimmed): \(error.localizedDescription)"
                }
                self.pullingModelName = nil
                self.pullProgress = nil
            }
        }
    }

    public func cancelPull() {
        pullTask?.cancel()
        pullTask = nil
        pullingModelName = nil
        pullProgress = nil
    }

    public func deleteModel(name: String) async {
        do {
            try await ollamaClient.deleteModel(name: name)
            await refreshOllama()
        } catch {
            activeErrorBanner = "Failed to delete \(name): \(error.localizedDescription)"
        }
    }
}
