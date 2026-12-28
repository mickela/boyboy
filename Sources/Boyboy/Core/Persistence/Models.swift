import Foundation
import SwiftData

// MARK: - Supporting Sendable Value Types

public enum MessageRole: String, Codable, Sendable, CaseIterable {
    case system
    case user
    case assistant
    case tool
}

public struct MessageAttachment: Codable, Sendable, Identifiable, Equatable {
    public var id: UUID
    public var filename: String
    public var mimeType: String
    public var isImage: Bool
    public var data: Data
    public var extractedText: String?

    public init(
        id: UUID = UUID(),
        filename: String,
        mimeType: String,
        isImage: Bool,
        data: Data,
        extractedText: String? = nil
    ) {
        self.id = id
        self.filename = filename
        self.mimeType = mimeType
        self.isImage = isImage
        self.data = data
        self.extractedText = extractedText
    }
}

public struct GenerationParameters: Codable, Sendable, Equatable {
    public var temperature: Double
    public var topP: Double
    public var topK: Int
    public var numCtx: Int
    public var repeatPenalty: Double
    public var seed: Int?
    public var keepAlive: String
    public var jsonMode: Bool

    public init(
        temperature: Double = 0.7,
        topP: Double = 0.9,
        topK: Int = 40,
        numCtx: Int = 8192,
        repeatPenalty: Double = 1.1,
        seed: Int? = nil,
        keepAlive: String = "5m",
        jsonMode: Bool = false
    ) {
        self.temperature = temperature
        self.topP = topP
        self.topK = topK
        self.numCtx = numCtx
        self.repeatPenalty = repeatPenalty
        self.seed = seed
        self.keepAlive = keepAlive
        self.jsonMode = jsonMode
    }

    public static let `default` = GenerationParameters()
}

public enum AutomationScheduleType: String, Codable, Sendable, CaseIterable, Identifiable {
    case interval
    case daily

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .interval: return "Every N Minutes"
        case .daily: return "Daily at Time"
        }
    }
}

public enum AutomationRunStatus: String, Codable, Sendable {
    case running
    case succeeded
    case failed
}

public struct RetrievedChunk: Codable, Sendable, Identifiable, Equatable {
    public var id: UUID
    public var documentName: String
    public var chunkIndex: Int
    public var content: String
    public var score: Float

    public init(
        id: UUID = UUID(),
        documentName: String,
        chunkIndex: Int,
        content: String,
        score: Float
    ) {
        self.id = id
        self.documentName = documentName
        self.chunkIndex = chunkIndex
        self.content = content
        self.score = score
    }
}

// MARK: - SwiftData Entities (SQLite-backed)

@Model
public final class Project {
    @Attribute(.unique) public var id: UUID
    public var name: String
    public var iconName: String
    public var folderPath: String?
    public var defaultModel: String?
    public var systemPrompt: String
    public var ragEnabled: Bool = true
    public var ragTopK: Int = 5
    public var createdAt: Date
    public var updatedAt: Date

    @Relationship(deleteRule: .cascade, inverse: \Conversation.project)
    public var conversations: [Conversation] = []

    @Relationship(deleteRule: .cascade, inverse: \KnowledgeDocument.project)
    public var knowledgeDocuments: [KnowledgeDocument] = []

    public init(
        id: UUID = UUID(),
        name: String,
        iconName: String = "folder",
        folderPath: String? = nil,
        defaultModel: String? = nil,
        systemPrompt: String = "",
        ragEnabled: Bool = true,
        ragTopK: Int = 5,
        createdAt: Date = .now,
        updatedAt: Date = .now
    ) {
        self.id = id
        self.name = name
        self.iconName = iconName
        self.folderPath = folderPath
        self.defaultModel = defaultModel
        self.systemPrompt = systemPrompt
        self.ragEnabled = ragEnabled
        self.ragTopK = ragTopK
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    public var sortedConversations: [Conversation] {
        conversations.sorted { lhs, rhs in
            if lhs.isPinned != rhs.isPinned { return lhs.isPinned }
            return lhs.updatedAt > rhs.updatedAt
        }
    }
}

@Model
public final class Conversation {
    @Attribute(.unique) public var id: UUID
    public var title: String
    public var modelName: String
    public var systemPrompt: String
    public var temperature: Double
    public var topP: Double
    public var topK: Int
    public var numCtx: Int
    public var repeatPenalty: Double
    public var seed: Int?
    public var keepAlive: String
    public var jsonMode: Bool
    public var isPinned: Bool
    public var activeLeafID: UUID?
    public var enabledToolsCSV: String = ""
    public var createdAt: Date
    public var updatedAt: Date

    public var project: Project?

    @Relationship(deleteRule: .cascade, inverse: \Message.conversation)
    public var messages: [Message] = []

    @Relationship(deleteRule: .cascade, inverse: \RequestLog.conversation)
    public var requestLogs: [RequestLog] = []

    public init(
        id: UUID = UUID(),
        title: String = "New Conversation",
        modelName: String = "",
        systemPrompt: String = "",
        parameters: GenerationParameters = .default,
        isPinned: Bool = false,
        project: Project? = nil,
        createdAt: Date = .now,
        updatedAt: Date = .now
    ) {
        self.id = id
        self.title = title
        self.modelName = modelName
        self.systemPrompt = systemPrompt
        self.temperature = parameters.temperature
        self.topP = parameters.topP
        self.topK = parameters.topK
        self.numCtx = parameters.numCtx
        self.repeatPenalty = parameters.repeatPenalty
        self.seed = parameters.seed
        self.keepAlive = parameters.keepAlive
        self.jsonMode = parameters.jsonMode
        self.isPinned = isPinned
        self.project = project
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    public var parameters: GenerationParameters {
        get {
            GenerationParameters(
                temperature: temperature,
                topP: topP,
                topK: topK,
                numCtx: numCtx,
                repeatPenalty: repeatPenalty,
                seed: seed,
                keepAlive: keepAlive,
                jsonMode: jsonMode
            )
        }
        set {
            temperature = newValue.temperature
            topP = newValue.topP
            topK = newValue.topK
            numCtx = newValue.numCtx
            repeatPenalty = newValue.repeatPenalty
            seed = newValue.seed
            keepAlive = newValue.keepAlive
            jsonMode = newValue.jsonMode
        }
    }

    public var enabledToolNames: Set<String> {
        get {
            Set(enabledToolsCSV.split(separator: ",").map { String($0).trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty })
        }
        set {
            enabledToolsCSV = newValue.sorted().joined(separator: ",")
        }
    }

    /// Returns the active linear conversation path from root to activeLeafID.
    public func activeBranchMessages() -> [Message] {
        guard !messages.isEmpty else { return [] }
        let byID = Dictionary(uniqueKeysWithValues: messages.map { ($0.id, $0) })

        let leaf: Message?
        if let activeLeafID, let found = byID[activeLeafID] {
            leaf = found
        } else {
            leaf = messages.max(by: { $0.createdAt < $1.createdAt })
        }

        guard var current = leaf else { return [] }
        var chain: [Message] = [current]
        var visited: Set<UUID> = [current.id]

        while let parentID = current.parentID,
              let parent = byID[parentID],
              !visited.contains(parent.id) {
            chain.append(parent)
            visited.insert(parent.id)
            current = parent
        }
        return chain.reversed()
    }

    /// Sibling messages sharing the same parentID, ordered by creation time.
    public func siblings(of message: Message) -> [Message] {
        messages
            .filter { $0.parentID == message.parentID }
            .sorted { $0.createdAt < $1.createdAt }
    }

    /// Walks down from a chosen branch node to its latest descendant leaf.
    public func latestDescendant(from messageID: UUID) -> UUID {
        var currentID = messageID
        var visited: Set<UUID> = [currentID]
        while true {
            let children = messages
                .filter { $0.parentID == currentID && !visited.contains($0.id) }
                .sorted { $0.createdAt < $1.createdAt }
            guard let next = children.last else { break }
            currentID = next.id
            visited.insert(currentID)
        }
        return currentID
    }
}

@Model
public final class Message {
    @Attribute(.unique) public var id: UUID
    public var roleRaw: String
    public var content: String
    public var thinkingContent: String
    public var parentID: UUID?
    public var modelName: String?
    public var promptTokens: Int?
    public var evalTokens: Int?
    public var tokensPerSecond: Double?
    public var durationMs: Int?
    public var attachmentsJSON: Data?
    public var toolName: String?
    public var toolCallsJSON: Data?
    public var createdAt: Date

    public var conversation: Conversation?

    public init(
        id: UUID = UUID(),
        role: MessageRole,
        content: String,
        thinkingContent: String = "",
        parentID: UUID? = nil,
        modelName: String? = nil,
        attachments: [MessageAttachment] = [],
        toolName: String? = nil,
        toolCallsJSON: Data? = nil,
        conversation: Conversation? = nil,
        createdAt: Date = .now
    ) {
        self.id = id
        self.roleRaw = role.rawValue
        self.content = content
        self.thinkingContent = thinkingContent
        self.parentID = parentID
        self.modelName = modelName
        self.attachmentsJSON = attachments.isEmpty ? nil : try? JSONEncoder().encode(attachments)
        self.toolName = toolName
        self.toolCallsJSON = toolCallsJSON
        self.conversation = conversation
        self.createdAt = createdAt
    }

    public var role: MessageRole {
        get { MessageRole(rawValue: roleRaw) ?? .user }
        set { roleRaw = newValue.rawValue }
    }

    public var attachments: [MessageAttachment] {
        get {
            guard let data = attachmentsJSON else { return [] }
            return (try? JSONDecoder().decode([MessageAttachment].self, from: data)) ?? []
        }
        set {
            attachmentsJSON = newValue.isEmpty ? nil : try? JSONEncoder().encode(newValue)
        }
    }
}

@Model
public final class PromptPreset {
    @Attribute(.unique) public var id: UUID
    public var name: String
    public var systemPrompt: String
    public var temperature: Double
    public var topP: Double
    public var topK: Int
    public var numCtx: Int
    public var repeatPenalty: Double
    public var jsonMode: Bool
    public var createdAt: Date

    public init(
        id: UUID = UUID(),
        name: String,
        systemPrompt: String,
        parameters: GenerationParameters = .default,
        createdAt: Date = .now
    ) {
        self.id = id
        self.name = name
        self.systemPrompt = systemPrompt
        self.temperature = parameters.temperature
        self.topP = parameters.topP
        self.topK = parameters.topK
        self.numCtx = parameters.numCtx
        self.repeatPenalty = parameters.repeatPenalty
        self.jsonMode = parameters.jsonMode
        self.createdAt = createdAt
    }

    public var parameters: GenerationParameters {
        GenerationParameters(
            temperature: temperature,
            topP: topP,
            topK: topK,
            numCtx: numCtx,
            repeatPenalty: repeatPenalty,
            seed: nil,
            keepAlive: "5m",
            jsonMode: jsonMode
        )
    }
}

@Model
public final class Automation {
    @Attribute(.unique) public var id: UUID
    public var name: String
    public var prompt: String
    public var modelName: String
    public var systemPrompt: String
    public var scheduleTypeRaw: String
    public var intervalMinutes: Int
    public var dailyHour: Int
    public var dailyMinute: Int
    public var isEnabled: Bool
    public var projectID: UUID?
    public var enabledToolsCSV: String = ""
    public var lastRunAt: Date?
    public var nextRunAt: Date?
    public var createdAt: Date

    @Relationship(deleteRule: .cascade, inverse: \AutomationRun.automation)
    public var runs: [AutomationRun] = []

    public init(
        id: UUID = UUID(),
        name: String,
        prompt: String,
        modelName: String,
        systemPrompt: String = "",
        scheduleType: AutomationScheduleType = .daily,
        intervalMinutes: Int = 60,
        dailyHour: Int = 9,
        dailyMinute: Int = 0,
        isEnabled: Bool = true,
        projectID: UUID? = nil,
        createdAt: Date = .now
    ) {
        self.id = id
        self.name = name
        self.prompt = prompt
        self.modelName = modelName
        self.systemPrompt = systemPrompt
        self.scheduleTypeRaw = scheduleType.rawValue
        self.intervalMinutes = max(1, intervalMinutes)
        self.dailyHour = dailyHour
        self.dailyMinute = dailyMinute
        self.isEnabled = isEnabled
        self.projectID = projectID
        self.createdAt = createdAt
        self.nextRunAt = Self.computeNextRun(
            scheduleType: scheduleType,
            intervalMinutes: max(1, intervalMinutes),
            dailyHour: dailyHour,
            dailyMinute: dailyMinute,
            from: createdAt
        )
    }

    public var scheduleType: AutomationScheduleType {
        get { AutomationScheduleType(rawValue: scheduleTypeRaw) ?? .interval }
        set { scheduleTypeRaw = newValue.rawValue }
    }

    public var enabledToolNames: Set<String> {
        get {
            Set(enabledToolsCSV.split(separator: ",").map { String($0).trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty })
        }
        set {
            enabledToolsCSV = newValue.sorted().joined(separator: ",")
        }
    }

    public var scheduleDescription: String {
        switch scheduleType {
        case .interval:
            if intervalMinutes == 60 { return "Every hour" }
            if intervalMinutes % 60 == 0 { return "Every \(intervalMinutes / 60) hours" }
            return "Every \(intervalMinutes) min"
        case .daily:
            return String(format: "Daily at %02d:%02d", dailyHour, dailyMinute)
        }
    }

    public static func computeNextRun(
        scheduleType: AutomationScheduleType,
        intervalMinutes: Int,
        dailyHour: Int,
        dailyMinute: Int,
        from referenceDate: Date = .now
    ) -> Date {
        switch scheduleType {
        case .interval:
            return referenceDate.addingTimeInterval(TimeInterval(max(1, intervalMinutes) * 60))
        case .daily:
            let calendar = Calendar.current
            var components = calendar.dateComponents([.year, .month, .day], from: referenceDate)
            components.hour = dailyHour
            components.minute = dailyMinute
            components.second = 0
            if let candidate = calendar.date(from: components), candidate > referenceDate {
                return candidate
            }
            let tomorrow = calendar.date(byAdding: .day, value: 1, to: referenceDate) ?? referenceDate
            var nextComponents = calendar.dateComponents([.year, .month, .day], from: tomorrow)
            nextComponents.hour = dailyHour
            nextComponents.minute = dailyMinute
            nextComponents.second = 0
            return calendar.date(from: nextComponents) ?? referenceDate.addingTimeInterval(86400)
        }
    }
}

@Model
public final class AutomationRun {
    @Attribute(.unique) public var id: UUID
    public var startedAt: Date
    public var finishedAt: Date?
    public var statusRaw: String
    public var errorMessage: String?
    public var conversationID: UUID?
    public var summary: String

    public var automation: Automation?

    public init(
        id: UUID = UUID(),
        startedAt: Date = .now,
        finishedAt: Date? = nil,
        status: AutomationRunStatus = .running,
        errorMessage: String? = nil,
        conversationID: UUID? = nil,
        summary: String = "",
        automation: Automation? = nil
    ) {
        self.id = id
        self.startedAt = startedAt
        self.finishedAt = finishedAt
        self.statusRaw = status.rawValue
        self.errorMessage = errorMessage
        self.conversationID = conversationID
        self.summary = summary
        self.automation = automation
    }

    public var status: AutomationRunStatus {
        get { AutomationRunStatus(rawValue: statusRaw) ?? .running }
        set { statusRaw = newValue.rawValue }
    }
}

@Model
public final class RequestLog {
    @Attribute(.unique) public var id: UUID
    public var endpoint: String
    public var modelName: String
    public var requestJSON: String
    public var responsePreview: String
    public var statusCode: Int
    public var durationMs: Int
    public var promptTokens: Int?
    public var evalTokens: Int?
    public var tokensPerSecond: Double?
    public var createdAt: Date

    public var conversation: Conversation?

    public init(
        id: UUID = UUID(),
        endpoint: String,
        modelName: String,
        requestJSON: String,
        responsePreview: String,
        statusCode: Int,
        durationMs: Int,
        promptTokens: Int? = nil,
        evalTokens: Int? = nil,
        tokensPerSecond: Double? = nil,
        conversation: Conversation? = nil,
        createdAt: Date = .now
    ) {
        self.id = id
        self.endpoint = endpoint
        self.modelName = modelName
        self.requestJSON = requestJSON
        self.responsePreview = responsePreview
        self.statusCode = statusCode
        self.durationMs = durationMs
        self.promptTokens = promptTokens
        self.evalTokens = evalTokens
        self.tokensPerSecond = tokensPerSecond
        self.conversation = conversation
        self.createdAt = createdAt
    }
}

@Model
public final class KnowledgeDocument {
    @Attribute(.unique) public var id: UUID
    public var filename: String
    public var sourcePath: String?
    public var fileSize: Int64
    public var chunkCount: Int
    public var embeddingModel: String
    public var indexedAt: Date

    public var project: Project?

    @Relationship(deleteRule: .cascade, inverse: \KnowledgeChunk.document)
    public var chunks: [KnowledgeChunk] = []

    public init(
        id: UUID = UUID(),
        filename: String,
        sourcePath: String? = nil,
        fileSize: Int64 = 0,
        chunkCount: Int = 0,
        embeddingModel: String,
        project: Project? = nil,
        indexedAt: Date = .now
    ) {
        self.id = id
        self.filename = filename
        self.sourcePath = sourcePath
        self.fileSize = fileSize
        self.chunkCount = chunkCount
        self.embeddingModel = embeddingModel
        self.project = project
        self.indexedAt = indexedAt
    }

    public var formattedSize: String {
        ByteCountFormatter.string(fromByteCount: fileSize, countStyle: .file)
    }
}

@Model
public final class KnowledgeChunk {
    @Attribute(.unique) public var id: UUID
    public var projectID: UUID
    public var documentName: String
    public var chunkIndex: Int
    public var content: String
    public var embeddingData: Data
    public var embeddingDimension: Int

    public var document: KnowledgeDocument?

    public init(
        id: UUID = UUID(),
        projectID: UUID,
        documentName: String,
        chunkIndex: Int,
        content: String,
        embeddingData: Data,
        embeddingDimension: Int,
        document: KnowledgeDocument? = nil
    ) {
        self.id = id
        self.projectID = projectID
        self.documentName = documentName
        self.chunkIndex = chunkIndex
        self.content = content
        self.embeddingData = embeddingData
        self.embeddingDimension = embeddingDimension
        self.document = document
    }
}
