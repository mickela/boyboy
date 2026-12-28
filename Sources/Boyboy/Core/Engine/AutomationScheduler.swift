import Foundation
import SwiftData
import UserNotifications

@MainActor
@Observable
public final class AutomationScheduler {
    public var runningAutomationIDs: Set<UUID> = []
    private var tickerTask: Task<Void, Never>?

    public init() {}

    public func start(modelContainer: ModelContainer, ollamaClient: OllamaClient) {
        guard tickerTask == nil else { return }

        tickerTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(30))
                guard !Task.isCancelled, let self else { break }
                await self.checkDueAutomations(modelContainer: modelContainer, ollamaClient: ollamaClient)
            }
        }
    }

    public func stop() {
        tickerTask?.cancel()
        tickerTask = nil
    }

    public func checkDueAutomations(modelContainer: ModelContainer, ollamaClient: OllamaClient) async {
        let context = modelContainer.mainContext
        let descriptor = FetchDescriptor<Automation>(predicate: #Predicate { $0.isEnabled })
        guard let automations = try? context.fetch(descriptor) else { return }

        let now = Date()
        for automation in automations {
            if let next = automation.nextRunAt, next <= now, !runningAutomationIDs.contains(automation.id) {
                await runNow(automation: automation, context: context, ollamaClient: ollamaClient)
            }
        }
    }

    public func runNow(
        automation: Automation,
        context: ModelContext,
        ollamaClient: OllamaClient
    ) async {
        guard !runningAutomationIDs.contains(automation.id) else { return }
        runningAutomationIDs.insert(automation.id)
        defer { runningAutomationIDs.remove(automation.id) }

        let run = AutomationRun(status: .running, automation: automation)
        context.insert(run)
        automation.lastRunAt = .now
        automation.nextRunAt = Automation.computeNextRun(
            scheduleType: automation.scheduleType,
            intervalMinutes: automation.intervalMinutes,
            dailyHour: automation.dailyHour,
            dailyMinute: automation.dailyMinute,
            from: .now
        )
        try? context.save()

        // Find target project or fallback to first project
        var targetProject: Project?
        if let projectID = automation.projectID {
            let desc = FetchDescriptor<Project>(predicate: #Predicate { $0.id == projectID })
            targetProject = (try? context.fetch(desc))?.first
        }
        if targetProject == nil {
            let desc = FetchDescriptor<Project>(sortBy: [SortDescriptor(\.createdAt)])
            targetProject = (try? context.fetch(desc))?.first
        }

        let dateLabel = Date.now.formatted(date: .abbreviated, time: .shortened)
        let conversation = Conversation(
            title: "[\(automation.name)] \(dateLabel)",
            modelName: automation.modelName,
            systemPrompt: automation.systemPrompt,
            project: targetProject
        )
        context.insert(conversation)

        let userMsg = Message(
            role: .user,
            content: automation.prompt,
            conversation: conversation
        )
        context.insert(userMsg)
        conversation.activeLeafID = userMsg.id
        run.conversationID = conversation.id
        try? context.save()

        var payloads: [OllamaChatMessagePayload] = []
        if !automation.systemPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            payloads.append(OllamaChatMessagePayload(role: "system", content: automation.systemPrompt))
        }
        payloads.append(OllamaChatMessagePayload(role: "user", content: automation.prompt))

        // Only allow read-only (non-approval) tools in unattended automations
        let safeToolNames = automation.enabledToolNames.filter { name in
            ToolRegistry.descriptor(named: name)?.requiresApproval == false
        }
        let toolDefs = ToolRegistry.definitions(for: safeToolNames)
        let toolContext = ToolExecutionContext(projectFolderPath: targetProject?.folderPath)

        var currentParentID = userMsg.id
        var lastAssistantText = ""

        do {
            let maxSteps = toolDefs.isEmpty ? 1 : 5
            for _ in 0..<maxSteps {
                let assistantMsg = Message(
                    role: .assistant,
                    content: "",
                    thinkingContent: "",
                    parentID: currentParentID,
                    modelName: automation.modelName,
                    conversation: conversation
                )
                context.insert(assistantMsg)
                conversation.activeLeafID = assistantMsg.id
                try? context.save()

                var toolCalls: [OllamaToolCall] = []
                let stream = await ollamaClient.streamChat(
                    model: automation.modelName,
                    messages: payloads,
                    parameters: .default,
                    tools: toolDefs.isEmpty ? nil : toolDefs
                )
                for try await event in stream {
                    switch event {
                    case .requestPrepared:
                        break
                    case .thinking(let chunk):
                        assistantMsg.thinkingContent += chunk
                    case .token(let chunk):
                        assistantMsg.content += chunk
                    case .toolCalls(let calls):
                        toolCalls.append(contentsOf: calls)
                    case .completed(let metrics, _):
                        assistantMsg.promptTokens = metrics.promptTokens
                        assistantMsg.evalTokens = metrics.evalTokens
                        assistantMsg.tokensPerSecond = metrics.tokensPerSecond
                        assistantMsg.durationMs = metrics.durationMs
                    }
                }

                if !toolCalls.isEmpty {
                    assistantMsg.toolCallsJSON = try? JSONEncoder().encode(toolCalls)
                }
                lastAssistantText = assistantMsg.content
                currentParentID = assistantMsg.id
                try? context.save()

                if toolCalls.isEmpty { break }

                payloads.append(
                    OllamaChatMessagePayload(
                        role: "assistant",
                        content: assistantMsg.content,
                        toolCalls: toolCalls
                    )
                )

                for call in toolCalls {
                    let output = await ToolRegistry.execute(call: call, context: toolContext)
                    let toolMsg = Message(
                        role: .tool,
                        content: output,
                        parentID: currentParentID,
                        toolName: call.function.name,
                        conversation: conversation
                    )
                    context.insert(toolMsg)
                    currentParentID = toolMsg.id
                    conversation.activeLeafID = toolMsg.id
                    payloads.append(
                        OllamaChatMessagePayload(
                            role: "tool",
                            content: output,
                            toolName: call.function.name
                        )
                    )
                }
                try? context.save()
            }

            run.status = .succeeded
            run.finishedAt = .now
            run.summary = String(lastAssistantText.prefix(160))
            conversation.updatedAt = .now
            try? context.save()

            postNotification(title: "Automation Finished: \(automation.name)", body: run.summary)
        } catch {
            let errMsg = Message(
                role: .assistant,
                content: "Automation failed: \(error.localizedDescription)",
                parentID: currentParentID,
                modelName: automation.modelName,
                conversation: conversation
            )
            context.insert(errMsg)
            conversation.activeLeafID = errMsg.id
            run.status = .failed
            run.finishedAt = .now
            run.errorMessage = error.localizedDescription
            try? context.save()
        }
    }

    private func postNotification(title: String, body: String) {
        // Only post UNUserNotificationCenter alerts when running as a bundled .app
        guard Bundle.main.bundleURL.pathExtension == "app" else { return }
        Task {
            let center = UNUserNotificationCenter.current()
            let granted = (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
            guard granted else { return }
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            content.sound = .default
            let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
            try? await center.add(request)
        }
    }
}
