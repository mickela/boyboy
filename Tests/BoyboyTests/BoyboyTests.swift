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
}
