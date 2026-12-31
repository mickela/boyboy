import Foundation
import SwiftData
import SwiftUI

public enum SidebarSection: Hashable, Sendable {
    case chat
    case knowledge
    case customizations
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

public enum ChatFontFamily: String, CaseIterable, Identifiable, Sendable {
    case avenirNext = "Avenir Next"
    case sfPro = "SF Pro"
    case sfRounded = "SF Rounded"
    case newYork = "New York"
    case sfMono = "SF Mono"

    public var id: String { rawValue }

    public func font(size: CGFloat, weight: Font.Weight = .regular) -> Font {
        switch self {
        case .avenirNext:
            switch weight {
            case .bold, .heavy, .black:
                return .custom("AvenirNext-Bold", size: size)
            case .semibold:
                return .custom("AvenirNext-DemiBold", size: size)
            case .medium:
                return .custom("AvenirNext-Medium", size: size)
            default:
                return .custom("AvenirNext-Regular", size: size)
            }
        case .sfPro:
            return .system(size: size, weight: weight, design: .default)
        case .sfRounded:
            return .system(size: size, weight: weight, design: .rounded)
        case .newYork:
            return .system(size: size, weight: weight, design: .serif)
        case .sfMono:
            return .system(size: size, weight: weight, design: .monospaced)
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

    public var chatFontFamily: ChatFontFamily {
        didSet {
            UserDefaults.standard.set(chatFontFamily.rawValue, forKey: "boyboy.chatFontFamily")
        }
    }

    public var chatFontSize: Double {
        didSet {
            UserDefaults.standard.set(chatFontSize, forKey: "boyboy.chatFontSize")
        }
    }

    public var chatLineSpacing: Double {
        didSet {
            UserDefaults.standard.set(chatLineSpacing, forKey: "boyboy.chatLineSpacing")
        }
    }

    public var quickLauncherEnabled: Bool {
        didSet {
            UserDefaults.standard.set(quickLauncherEnabled, forKey: "boyboy.quickLauncherEnabled")
        }
    }

    // Desktop Notification Preferences
    public var notificationsEnabled: Bool {
        didSet {
            UserDefaults.standard.set(notificationsEnabled, forKey: "boyboy.notificationsEnabled")
        }
    }

    public var notifyOnlyWhenInBackground: Bool {
        didSet {
            UserDefaults.standard.set(notifyOnlyWhenInBackground, forKey: "boyboy.notifyOnlyWhenInBackground")
        }
    }

    public var notifyOnPermissionNeeded: Bool {
        didSet {
            UserDefaults.standard.set(notifyOnPermissionNeeded, forKey: "boyboy.notifyOnPermissionNeeded")
        }
    }

    public var notifyOnMessageAnswered: Bool {
        didSet {
            UserDefaults.standard.set(notifyOnMessageAnswered, forKey: "boyboy.notifyOnMessageAnswered")
        }
    }

    public var notifyOnTaskCompleted: Bool {
        didSet {
            UserDefaults.standard.set(notifyOnTaskCompleted, forKey: "boyboy.notifyOnTaskCompleted")
        }
    }

    public var notificationSound: NotificationSoundOption {
        didSet {
            UserDefaults.standard.set(notificationSound.rawValue, forKey: "boyboy.notificationSound")
        }
    }

    public var notificationPreferences: NotificationPreferences {
        NotificationPreferences(
            enabled: notificationsEnabled,
            onlyWhenInBackground: notifyOnlyWhenInBackground,
            onPermissionNeeded: notifyOnPermissionNeeded,
            onMessageAnswered: notifyOnMessageAnswered,
            onTaskCompleted: notifyOnTaskCompleted,
            sound: notificationSound
        )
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

    // Customizations (Skills & Rules)
    public var disabledCustomizationIDs: Set<String> {
        didSet {
            UserDefaults.standard.set(Array(disabledCustomizationIDs), forKey: "boyboy.disabledCustomizations")
        }
    }
    public var customizationsVersion: Int = 0

    // Streaming Tasks per Conversation
    public var streamingConversationIDs: Set<UUID> = []
    public var lastRetrievedChunksByConversation: [UUID: [RetrievedChunk]] = [:]
    public var pendingToolApproval: PendingToolApproval?
    private var approvalContinuation: CheckedContinuation<Bool, Never>?
    private var activeTasks: [UUID: Task<Void, Never>] = [:]

    public init() {
        let savedURL = UserDefaults.standard.string(forKey: "boyboy.ollamaBaseURL") ?? "http://localhost:11434"
        let savedModel = UserDefaults.standard.string(forKey: "boyboy.defaultModel") ?? ""
        let savedEmbeddingModel = UserDefaults.standard.string(forKey: "boyboy.defaultEmbeddingModel") ?? "nomic-embed-text"
        let savedAppearance = UserDefaults.standard.string(forKey: "boyboy.appearance")
            .flatMap(AppAppearance.init(rawValue:)) ?? .dark
        let savedFontFamily = UserDefaults.standard.string(forKey: "boyboy.chatFontFamily")
            .flatMap(ChatFontFamily.init(rawValue:)) ?? .avenirNext
        let savedFontSize = UserDefaults.standard.object(forKey: "boyboy.chatFontSize") as? Double ?? 14.5
        let savedLineSpacing = UserDefaults.standard.object(forKey: "boyboy.chatLineSpacing") as? Double ?? 7.5
        let savedQuickLauncher = UserDefaults.standard.object(forKey: "boyboy.quickLauncherEnabled") as? Bool ?? true
        let savedNotifEnabled = UserDefaults.standard.object(forKey: "boyboy.notificationsEnabled") as? Bool ?? true
        let savedNotifBgOnly = UserDefaults.standard.object(forKey: "boyboy.notifyOnlyWhenInBackground") as? Bool ?? true
        let savedNotifPerm = UserDefaults.standard.object(forKey: "boyboy.notifyOnPermissionNeeded") as? Bool ?? true
        let savedNotifMsg = UserDefaults.standard.object(forKey: "boyboy.notifyOnMessageAnswered") as? Bool ?? true
        let savedNotifTask = UserDefaults.standard.object(forKey: "boyboy.notifyOnTaskCompleted") as? Bool ?? true
        let savedNotifSound = UserDefaults.standard.string(forKey: "boyboy.notificationSound")
            .flatMap(NotificationSoundOption.init(rawValue:)) ?? .glass
        let savedDisabledCustomizations = Set(
            UserDefaults.standard.stringArray(forKey: "boyboy.disabledCustomizations") ?? []
        )

        self.ollamaBaseURL = savedURL
        self.defaultModel = savedModel
        self.defaultEmbeddingModel = savedEmbeddingModel
        self.appearance = savedAppearance
        self.chatFontFamily = savedFontFamily
        self.chatFontSize = savedFontSize
        self.chatLineSpacing = savedLineSpacing
        self.quickLauncherEnabled = savedQuickLauncher
        self.notificationsEnabled = savedNotifEnabled
        self.notifyOnlyWhenInBackground = savedNotifBgOnly
        self.notifyOnPermissionNeeded = savedNotifPerm
        self.notifyOnMessageAnswered = savedNotifMsg
        self.notifyOnTaskCompleted = savedNotifTask
        self.notificationSound = savedNotifSound
        self.disabledCustomizationIDs = savedDisabledCustomizations
        self.ollamaClient = OllamaClient(baseURLString: savedURL)
        CustomizationManager.ensureGlobalDirectoriesExist()
    }

    public func isCustomizationEnabled(_ id: String) -> Bool {
        !disabledCustomizationIDs.contains(id)
    }

    public func setCustomizationEnabled(_ id: String, enabled: Bool) {
        if enabled {
            disabledCustomizationIDs.remove(id)
        } else {
            disabledCustomizationIDs.insert(id)
        }
        customizationsVersion += 1
    }

    public func notifyCustomizationsChanged() {
        customizationsVersion += 1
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
        conversation.enabledToolNames = ["web_search", "fetch_url"]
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
        if pendingToolApproval?.conversationID == conversationID {
            resolveToolApproval(approved: false)
        }
        activeTasks[conversationID]?.cancel()
        activeTasks[conversationID] = nil
        streamingConversationIDs.remove(conversationID)
    }

    public func resolveToolApproval(approved: Bool) {
        let cont = approvalContinuation
        approvalContinuation = nil
        pendingToolApproval = nil
        cont?.resume(returning: approved)
    }

    private func requestToolApproval(conversationID: UUID, call: OllamaToolCall) async -> Bool {
        let desc = "\(call.function.name)(\(call.argumentsSummary))"
        NotificationService.shared.notify(
            kind: .permissionNeeded,
            title: "Permission Required",
            body: "Boyboy wants to run: \(desc)",
            preferences: notificationPreferences
        )
        return await withCheckedContinuation { continuation in
            self.pendingToolApproval = PendingToolApproval(
                conversationID: conversationID,
                toolCall: call,
                description: desc
            )
            self.approvalContinuation = continuation
        }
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

        // Build initial payload history from active branch up to userMessage
        let branch = conversation.activeBranchMessages()
        var payloads: [OllamaChatMessagePayload] = []

        var effectiveSystem = conversation.systemPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        var enabledTools = conversation.enabledToolNames

        // Inject active Rules & Skills (Global + Project override)
        let loadedRules = CustomizationManager.loadRules(projectFolderPath: conversation.project?.folderPath)
        let loadedSkills = CustomizationManager.loadSkills(projectFolderPath: conversation.project?.folderPath)
        let activeSkillsCount = loadedSkills.filter { !disabledCustomizationIDs.contains($0.id) }.count
        let customizationPrompt = CustomizationManager.buildCustomizationPrompt(
            rules: loadedRules,
            skills: loadedSkills,
            disabledIDs: disabledCustomizationIDs,
            userMessage: userMessage.content
        )
        if !customizationPrompt.isEmpty {
            effectiveSystem = effectiveSystem.isEmpty
                ? customizationPrompt
                : (effectiveSystem + "\n\n" + customizationPrompt)
        }
        if activeSkillsCount > 0 {
            enabledTools.insert("read_skill")
        }

        if enabledTools.contains("web_search") {
            let webHint = "You have access to the `web_search` and `fetch_url` tools. Whenever the user asks about current events, recent information, specific websites, people, companies, or anything you are not 100% certain about, call `web_search` first instead of guessing or saying you don't know. Use `fetch_url` if you need full details from a result URL."
            effectiveSystem = effectiveSystem.isEmpty ? webHint : (effectiveSystem + "\n\n" + webHint)
        }

        let hasLocalAgentTools = !enabledTools.intersection(ToolRegistry.agentToolNames).isEmpty
        if hasLocalAgentTools {
            let homeDir = FileManager.default.homeDirectoryForCurrentUser.path
            let projectDir = conversation.project?.folderPath ?? "(none linked)"
            let agentHint = """
            You are a capable local macOS agent with filesystem and shell tools.
            Environment:
            - OS: macOS (zsh)
            - Home directory: \(homeDir)
            - Downloads directory: \(homeDir)/Downloads
            - Documents directory: \(homeDir)/Documents
            - Linked project folder: \(projectDir)

            Rules for executing tasks reliably:
            1. ALWAYS discover exact paths first using `list_directory` or `find_files`. Never guess relative paths.
            2. ALWAYS prefer dedicated tools (`create_pdf`, `create_docx`, `create_xlsx`, `create_pptx`, `create_file`, `unzip_archive`, `copy_file`, `write_file`, `read_file`, `list_directory`, `find_files`) over `run_shell` — they handle formatting and spaces in filenames automatically with zero shell-quoting bugs.
            3. If you use `run_shell`, quote paths with spaces using double quotes WITHOUT backslashes inside quotes (correct: `sips -z 1024 1024 "/tmp/out/boyboy logo.png"`).
            4. NEVER repeat the exact same failed tool call. If a tool returns an error, analyze why it failed and try a different command or tool.
            5. For macOS/SwiftUI app icons, locate `Assets.xcassets`, unzip to a temp folder with `unzip_archive`, copy the chosen PNG into `Assets.xcassets/AppIcon.appiconset/` with `copy_file`, write `Contents.json` with `write_file`, and verify with `list_directory`.
            """
            effectiveSystem = effectiveSystem.isEmpty ? agentHint : (effectiveSystem + "\n\n" + agentHint)
        }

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
            let decodedToolCalls: [OllamaToolCall]? = msg.toolCallsJSON.flatMap {
                try? JSONDecoder().decode([OllamaToolCall].self, from: $0)
            }
            payloads.append(
                OllamaChatMessagePayload(
                    role: msg.role.rawValue,
                    content: content,
                    images: imageB64.isEmpty ? nil : imageB64,
                    toolCalls: decodedToolCalls,
                    toolName: msg.toolName
                )
            )
        }

        let params = conversation.parameters
        let convID = conversation.id
        let queryText = userMessage.content
        let projectForRAG = conversation.project
        let embeddingModelForRAG = defaultEmbeddingModel
        let toolDefs = ToolRegistry.definitions(for: enabledTools)
        let toolExecContext = ToolExecutionContext(projectFolderPath: conversation.project?.folderPath)
        let startingParentID = userMessage.id

        streamingConversationIDs.insert(convID)

        let task = Task { [weak self] in
            guard let self else { return }
            var finalPayloads = payloads
            var currentParentID = startingParentID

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

            let maxAgentSteps = toolDefs.isEmpty ? 1 : 16
            var callSignatureCounts: [String: Int] = [:]
            var consecutiveRepeats = 0

            for _ in 0..<maxAgentSteps {
                if Task.isCancelled { break }

                let assistantMessage = Message(
                    role: .assistant,
                    content: "",
                    thinkingContent: "",
                    parentID: currentParentID,
                    modelName: modelName,
                    conversation: conversation
                )
                context.insert(assistantMessage)
                conversation.activeLeafID = assistantMessage.id
                try? context.save()

                var capturedRequestJSON = "{}"
                var receivedToolCalls: [OllamaToolCall] = []

                do {
                    let stream = await ollamaClient.streamChat(
                        model: modelName,
                        messages: finalPayloads,
                        parameters: params,
                        tools: toolDefs.isEmpty ? nil : toolDefs
                    )

                    for try await event in stream {
                        switch event {
                        case .requestPrepared(let json):
                            capturedRequestJSON = json
                        case .thinking(let chunk):
                            assistantMessage.thinkingContent += chunk
                        case .token(let chunk):
                            assistantMessage.content += chunk
                        case .toolCalls(let calls):
                            receivedToolCalls.append(contentsOf: calls)
                        case .completed(let metrics, let statusCode):
                            assistantMessage.promptTokens = metrics.promptTokens
                            assistantMessage.evalTokens = metrics.evalTokens
                            assistantMessage.tokensPerSecond = metrics.tokensPerSecond
                            assistantMessage.durationMs = metrics.durationMs
                            conversation.updatedAt = .now

                            if !receivedToolCalls.isEmpty {
                                assistantMessage.toolCallsJSON = try? JSONEncoder().encode(receivedToolCalls)
                            }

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
                    try? context.save()
                    break
                }

                currentParentID = assistantMessage.id
                try? context.save()

                // If the model did not request any tools, we're done!
                if receivedToolCalls.isEmpty || Task.isCancelled {
                    break
                }

                // Append assistant turn with tool_calls to the payload history
                finalPayloads.append(
                    OllamaChatMessagePayload(
                        role: "assistant",
                        content: assistantMessage.content,
                        toolCalls: receivedToolCalls
                    )
                )

                // Execute each requested tool and persist tool result messages
                var hitHardLoop = false
                for call in receivedToolCalls {
                    if Task.isCancelled { break }
                    let signature = "\(call.function.name)|\(call.argumentsSummary)"
                    let priorCount = callSignatureCounts[signature, default: 0]
                    callSignatureCounts[signature] = priorCount + 1

                    let descriptor = ToolRegistry.descriptor(named: call.function.name)
                    let toolOutput: String

                    if priorCount >= 1 {
                        consecutiveRepeats += 1
                        toolOutput = "STOP: You already executed this exact tool call (\(call.function.name)) with the exact same arguments. Do NOT repeat identical calls. Read the previous output/error carefully and use a DIFFERENT tool (such as unzip_archive, copy_file, write_file, or list_directory) or fix your arguments."
                        if consecutiveRepeats >= 3 {
                            hitHardLoop = true
                        }
                    } else if descriptor?.requiresApproval == true {
                        consecutiveRepeats = 0
                        let approved = await self.requestToolApproval(conversationID: convID, call: call)
                        if approved && !Task.isCancelled {
                            toolOutput = await ToolRegistry.execute(call: call, context: toolExecContext)
                        } else {
                            toolOutput = "User denied execution of tool '\(call.function.name)'."
                        }
                    } else {
                        consecutiveRepeats = 0
                        toolOutput = await ToolRegistry.execute(call: call, context: toolExecContext)
                    }

                    let toolMessage = Message(
                        role: .tool,
                        content: toolOutput,
                        parentID: currentParentID,
                        toolName: call.function.name,
                        conversation: conversation
                    )
                    context.insert(toolMessage)
                    currentParentID = toolMessage.id
                    conversation.activeLeafID = toolMessage.id
                    try? context.save()

                    finalPayloads.append(
                        OllamaChatMessagePayload(
                            role: "tool",
                            content: toolOutput,
                            toolName: call.function.name
                        )
                    )
                }

                if hitHardLoop {
                    break
                }
            }

            conversation.updatedAt = .now
            try? context.save()
            self.streamingConversationIDs.remove(convID)
            self.activeTasks[convID] = nil

            if !Task.isCancelled,
               let latestReply = conversation.activeBranchMessages().last,
               latestReply.role == .assistant,
               !latestReply.content.isEmpty {
                NotificationService.shared.notify(
                    kind: .messageAnswered,
                    title: conversation.title,
                    body: String(latestReply.content.prefix(140)),
                    preferences: self.notificationPreferences
                )
            }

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
                NotificationService.shared.notify(
                    kind: .taskCompleted,
                    title: "Model Ready",
                    body: "\(trimmed) has finished downloading in Ollama.",
                    preferences: self.notificationPreferences
                )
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
