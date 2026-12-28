import SwiftData
import SwiftUI

public struct AutomationsView: View {
    @Environment(AppState.self) private var appState
    @Environment(AutomationScheduler.self) private var scheduler
    @Environment(\.modelContext) private var modelContext

    @Query(sort: \Automation.createdAt, order: .reverse) private var automations: [Automation]
    @Query(sort: \Project.createdAt) private var projects: [Project]

    @State private var showCreateSheet = false

    public init() {}

    public var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Automations")
                        .font(.title2.weight(.semibold))
                    Text("Schedule recurring local Ollama prompts. Each run is saved as a conversation in SQLite.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    showCreateSheet = true
                } label: {
                    Label("New Automation", systemImage: "plus")
                }
                .buttonStyle(.borderedProminent)
            }
            .padding(20)

            Divider().opacity(0.4)

            if automations.isEmpty {
                ContentUnavailableView(
                    "No Automations Yet",
                    systemImage: "clock.arrow.2.circlepath",
                    description: Text("Create scheduled local AI tasks like daily digests, code checks, or study prompts.")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 12) {
                        ForEach(automations) { automation in
                            AutomationCardView(
                                automation: automation,
                                isRunning: scheduler.runningAutomationIDs.contains(automation.id),
                                onRunNow: {
                                    Task {
                                        await scheduler.runNow(
                                            automation: automation,
                                            context: modelContext,
                                            ollamaClient: appState.ollamaClient
                                        )
                                    }
                                },
                                onOpenConversation: { convID in
                                    appState.selectedConversationID = convID
                                    appState.selectedSection = .chat
                                },
                                onDelete: {
                                    modelContext.delete(automation)
                                    try? modelContext.save()
                                }
                            )
                        }
                    }
                    .padding(20)
                }
            }
        }
        .sheet(isPresented: $showCreateSheet) {
            CreateAutomationSheet(
                projects: projects,
                models: appState.installedModels,
                defaultModel: appState.defaultModel
            ) { newAutomation in
                modelContext.insert(newAutomation)
                try? modelContext.save()
            }
        }
    }
}

private struct AutomationCardView: View {
    @Bindable var automation: Automation
    let isRunning: Bool
    let onRunNow: () -> Void
    let onOpenConversation: (UUID) -> Void
    let onDelete: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Toggle("", isOn: $automation.isEnabled)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.small)

                VStack(alignment: .leading, spacing: 2) {
                    Text(automation.name)
                        .font(.headline)
                    HStack(spacing: 8) {
                        Label(automation.scheduleDescription, systemImage: "clock")
                        Text("•")
                        Label(automation.modelName, systemImage: "cpu")
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }

                Spacer()

                if isRunning {
                    ProgressView().controlSize(.small)
                } else {
                    Button(action: onRunNow) {
                        Label("Run Now", systemImage: "play.fill")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }

                Button(role: .destructive, action: onDelete) {
                    Image(systemName: "trash")
                }
                .buttonStyle(.borderless)
            }

            Text(automation.prompt)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(2)

            HStack(spacing: 14) {
                if let last = automation.lastRunAt {
                    Text("Last run: \(last, style: .relative) ago")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
                if automation.isEnabled, let next = automation.nextRunAt {
                    Text("Next run: \(next.formatted(date: .abbreviated, time: .shortened))")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
            }

            let recentRuns = automation.runs.sorted { $0.startedAt > $1.startedAt }.prefix(3)
            if !recentRuns.isEmpty {
                Divider().opacity(0.3)
                VStack(alignment: .leading, spacing: 6) {
                    Text("Recent Runs")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)

                    ForEach(Array(recentRuns)) { run in
                        HStack {
                            Image(systemName: run.status == .succeeded ? "checkmark.circle.fill" : (run.status == .failed ? "xmark.circle.fill" : "clock"))
                                .foregroundStyle(run.status == .succeeded ? .green : (run.status == .failed ? .red : .orange))
                                .font(.caption)

                            Text(run.startedAt.formatted(date: .abbreviated, time: .shortened))
                                .font(.caption.monospaced())
                                .foregroundStyle(.secondary)

                            Text(run.summary.isEmpty ? (run.errorMessage ?? "Running...") : run.summary)
                                .font(.caption)
                                .lineLimit(1)
                                .foregroundStyle(.secondary)

                            Spacer()

                            if let convID = run.conversationID {
                                Button("Open Chat") {
                                    onOpenConversation(convID)
                                }
                                .font(.caption)
                                .buttonStyle(.link)
                            }
                        }
                    }
                }
            }
        }
        .padding(14)
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(Color.primary.opacity(0.08), lineWidth: 1)
        )
    }
}

private struct CreateAutomationSheet: View {
    @Environment(\.dismiss) private var dismiss

    let projects: [Project]
    let models: [OllamaModelInfo]
    let defaultModel: String
    let onCreate: (Automation) -> Void

    @State private var name = ""
    @State private var prompt = ""
    @State private var systemPrompt = ""
    @State private var selectedModel: String = ""
    @State private var selectedProjectID: UUID?
    @State private var scheduleType: AutomationScheduleType = .daily
    @State private var intervalMinutes: Int = 60
    @State private var dailyHour: Int = 9
    @State private var dailyMinute: Int = 0
    @State private var selectedTools: Set<String> = []

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("New Automation")
                .font(.title3.weight(.semibold))

            Form {
                TextField("Name", text: $name, prompt: Text("e.g. Morning Summary"))

                Picker("Model", selection: $selectedModel) {
                    ForEach(models) { model in
                        Text(model.name).tag(model.name)
                    }
                }

                Picker("Save Output to Project", selection: $selectedProjectID) {
                    ForEach(projects) { project in
                        Text(project.name).tag(Optional(project.id))
                    }
                }

                Picker("Schedule", selection: $scheduleType) {
                    ForEach(AutomationScheduleType.allCases) { type in
                        Text(type.displayName).tag(type)
                    }
                }

                if scheduleType == .interval {
                    Stepper("Every \(intervalMinutes) minutes", value: $intervalMinutes, in: 5...1440, step: 5)
                } else {
                    HStack {
                        Stepper("Hour: \(String(format: "%02d", dailyHour))", value: $dailyHour, in: 0...23)
                        Stepper("Min: \(String(format: "%02d", dailyMinute))", value: $dailyMinute, in: 0...55, step: 5)
                    }
                }

                Section("Prompt") {
                    TextEditor(text: $prompt)
                        .frame(minHeight: 80)
                }

                Section("System Prompt (Optional)") {
                    TextField("Optional instructions...", text: $systemPrompt)
                }

                Section("Read-Only Agent Tools (Optional)") {
                    ForEach(ToolRegistry.allTools.filter { !$0.requiresApproval }) { tool in
                        Toggle(tool.displayName, isOn: Binding(
                            get: { selectedTools.contains(tool.name) },
                            set: { enabled in
                                if enabled { selectedTools.insert(tool.name) }
                                else { selectedTools.remove(tool.name) }
                            }
                        ))
                    }
                }
            }
            .formStyle(.grouped)

            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Create") {
                    let automation = Automation(
                        name: name.trimmingCharacters(in: .whitespacesAndNewlines),
                        prompt: prompt.trimmingCharacters(in: .whitespacesAndNewlines),
                        modelName: selectedModel,
                        systemPrompt: systemPrompt,
                        scheduleType: scheduleType,
                        intervalMinutes: intervalMinutes,
                        dailyHour: dailyHour,
                        dailyMinute: dailyMinute,
                        isEnabled: true,
                        projectID: selectedProjectID
                    )
                    automation.enabledToolNames = selectedTools
                    onCreate(automation)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || selectedModel.isEmpty)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 480, height: 520)
        .onAppear {
            selectedModel = defaultModel.isEmpty ? (models.first?.name ?? "") : defaultModel
            selectedProjectID = projects.first?.id
        }
    }
}
