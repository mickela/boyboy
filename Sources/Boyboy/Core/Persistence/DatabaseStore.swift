import Foundation
import SwiftData

public enum DatabaseStore {
    public static let schema = Schema([
        Project.self,
        Conversation.self,
        Message.self,
        PromptPreset.self,
        Automation.self,
        AutomationRun.self,
        RequestLog.self,
        KnowledgeDocument.self,
        KnowledgeChunk.self
    ])

    /// Predictable SQLite database file path in Application Support.
    public static var databaseURL: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let folder = appSupport.appendingPathComponent("Boyboy", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent("boyboy.sqlite")
    }

    public static func makeContainer(inMemory: Bool = false) throws -> ModelContainer {
        let config: ModelConfiguration
        if inMemory {
            config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        } else {
            config = ModelConfiguration(schema: schema, url: databaseURL)
        }
        return try ModelContainer(for: schema, configurations: [config])
    }

    @MainActor
    public static func seedDefaultsIfNeeded(context: ModelContext) {
        let projectDescriptor = FetchDescriptor<Project>()
        let existingProjects = (try? context.fetch(projectDescriptor)) ?? []
        if existingProjects.isEmpty {
            let general = Project(
                name: "General",
                iconName: "tray.full",
                systemPrompt: ""
            )
            context.insert(general)
        }

        let presetDescriptor = FetchDescriptor<PromptPreset>()
        let existingPresets = (try? context.fetch(presetDescriptor)) ?? []
        if existingPresets.isEmpty {
            let defaults: [PromptPreset] = [
                PromptPreset(
                    name: "Precise Coder",
                    systemPrompt: "You are a senior software engineer. Give concise, accurate code with clear explanations and no unnecessary filler.",
                    parameters: GenerationParameters(temperature: 0.2, topP: 0.9, topK: 40, numCtx: 16384)
                ),
                PromptPreset(
                    name: "Creative Writer",
                    systemPrompt: "You are an imaginative and eloquent writer. Use vivid language and varied pacing.",
                    parameters: GenerationParameters(temperature: 0.95, topP: 0.95, topK: 60, numCtx: 8192)
                ),
                PromptPreset(
                    name: "Strict JSON Extractor",
                    systemPrompt: "Respond ONLY with valid JSON matching the user's requested schema. Do not include markdown fences or commentary.",
                    parameters: GenerationParameters(temperature: 0.1, topP: 0.8, topK: 20, numCtx: 8192, jsonMode: true)
                )
            ]
            for preset in defaults {
                context.insert(preset)
            }
        }

        try? context.save()
    }
}
