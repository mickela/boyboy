import AppKit
import SwiftData
import SwiftUI

public struct InspectorView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \PromptPreset.createdAt) private var presets: [PromptPreset]

    @Bindable public var conversation: Conversation

    @State private var selectedTab: InspectorTab = .parameters
    @State private var showSavePresetAlert = false
    @State private var newPresetName = ""

    public enum InspectorTab: String, CaseIterable, Identifiable {
        case parameters = "Params"
        case context = "Context"
        case tools = "Tools"
        case api = "API"
        case info = "Info"

        public var id: String { rawValue }

        public var iconName: String {
            switch self {
            case .parameters: return "slider.horizontal.3"
            case .context: return "books.vertical"
            case .tools: return "wrench.and.screwdriver"
            case .api: return "curlybraces"
            case .info: return "info.circle"
            }
        }
    }

    public init(conversation: Conversation) {
        self.conversation = conversation
    }

    public var body: some View {
        VStack(spacing: 0) {
            // Inspector title header
            HStack {
                Label("Inspector", systemImage: "sidebar.right")
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                Button {
                    appState.showInspector = false
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 22, height: 22)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Close Inspector")
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 8)

            // Non-overflowing compact icon+label tab bar
            HStack(spacing: 4) {
                ForEach(InspectorTab.allCases) { tab in
                    let isSelected = selectedTab == tab
                    Button {
                        selectedTab = tab
                    } label: {
                        VStack(spacing: 3) {
                            Image(systemName: tab.iconName)
                                .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
                            Text(tab.rawValue)
                                .font(.system(size: 10, weight: isSelected ? .semibold : .medium))
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .background(
                            isSelected ? Color.accentColor.opacity(0.18) : Color.clear,
                            in: RoundedRectangle(cornerRadius: 7)
                        )
                        .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 10)

            Divider().opacity(0.4)

            switch selectedTab {
            case .parameters:
                parametersTab
            case .context:
                contextTab
            case .tools:
                toolsTab
            case .api:
                apiInspectorTab
            case .info:
                infoTab
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .alert("Save as Preset", isPresented: $showSavePresetAlert) {
            TextField("Preset name", text: $newPresetName)
            Button("Cancel", role: .cancel) { newPresetName = "" }
            Button("Save") {
                let name = newPresetName.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !name.isEmpty else { return }
                let preset = PromptPreset(
                    name: name,
                    systemPrompt: conversation.systemPrompt,
                    parameters: conversation.parameters
                )
                modelContext.insert(preset)
                try? modelContext.save()
                newPresetName = ""
            }
        }
    }

    // MARK: - Parameters Tab

    private var parametersTab: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                // Preset quick apply
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Prompt Preset")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Save Current") {
                            showSavePresetAlert = true
                        }
                        .font(.caption)
                        .buttonStyle(.link)
                    }

                    Menu {
                        ForEach(presets) { preset in
                            Button(preset.name) {
                                conversation.systemPrompt = preset.systemPrompt
                                conversation.parameters = preset.parameters
                                try? modelContext.save()
                            }
                        }
                    } label: {
                        HStack {
                            Text("Apply a preset...")
                                .font(.subheadline)
                            Spacer()
                            Image(systemName: "chevron.down")
                                .font(.caption)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
                    }
                    .menuStyle(.borderlessButton)
                }

                // System Prompt
                VStack(alignment: .leading, spacing: 6) {
                    Text("System Prompt")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    TextEditor(text: $conversation.systemPrompt)
                        .font(.system(size: 12.5))
                        .frame(minHeight: 90, maxHeight: 150)
                        .padding(6)
                        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
                }

                Divider().opacity(0.4)

                // Sliders
                sliderRow(
                    title: "Temperature",
                    value: $conversation.temperature,
                    range: 0.0...2.0,
                    step: 0.05,
                    format: "%.2f"
                )

                sliderRow(
                    title: "Top P",
                    value: $conversation.topP,
                    range: 0.0...1.0,
                    step: 0.05,
                    format: "%.2f"
                )

                HStack {
                    Text("Top K")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    TextField("40", value: $conversation.topK, format: .number)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 72)
                        .multilineTextAlignment(.trailing)
                }

                HStack {
                    Text("Context Length (num_ctx)")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Picker("", selection: $conversation.numCtx) {
                        Text("2K").tag(2048)
                        Text("4K").tag(4096)
                        Text("8K").tag(8192)
                        Text("16K").tag(16384)
                        Text("32K").tag(32768)
                        Text("64K").tag(65536)
                        Text("128K").tag(131072)
                    }
                    .labelsHidden()
                    .frame(width: 90)
                }

                sliderRow(
                    title: "Repeat Penalty",
                    value: $conversation.repeatPenalty,
                    range: 0.8...2.0,
                    step: 0.05,
                    format: "%.2f"
                )

                HStack {
                    Text("Keep Alive")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    TextField("5m", text: $conversation.keepAlive)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 72)
                        .multilineTextAlignment(.trailing)
                }

                Toggle("JSON Structured Output", isOn: $conversation.jsonMode)
                    .font(.subheadline)

                Button("Reset to Defaults") {
                    conversation.parameters = .default
                    try? modelContext.save()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .onChange(of: conversation.temperature) { _, _ in try? modelContext.save() }
        .onChange(of: conversation.topP) { _, _ in try? modelContext.save() }
        .onChange(of: conversation.numCtx) { _, _ in try? modelContext.save() }
        .onChange(of: conversation.jsonMode) { _, _ in try? modelContext.save() }
    }

    private func sliderRow(
        title: String,
        value: Binding<Double>,
        range: ClosedRange<Double>,
        step: Double,
        format: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Text(String(format: format, value.wrappedValue))
                    .font(.system(size: 12, design: .monospaced))
            }
            Slider(value: value, in: range, step: step)
        }
    }

    // MARK: - Context / RAG Tab

    private var contextTab: some View {
        let project = conversation.project
        let retrieved = appState.lastRetrievedChunksByConversation[conversation.id] ?? []

        return ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                GroupBox("Project Knowledge (RAG)") {
                    VStack(alignment: .leading, spacing: 8) {
                        if let project {
                            Toggle("Use Project Knowledge", isOn: Binding(
                                get: { project.ragEnabled },
                                set: {
                                    project.ragEnabled = $0
                                    try? modelContext.save()
                                }
                            ))
                            .font(.caption.weight(.medium))

                            infoRow("Project", project.name)
                            infoRow("Indexed Files", "\(project.knowledgeDocuments.count)")
                            infoRow("Top-K Chunks", "\(project.ragTopK)")

                            Button("Manage Knowledge...") {
                                appState.selectedSection = .knowledge
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        } else {
                            Text("No project assigned.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 4)
                }

                GroupBox("Active Skills & Rules") {
                    let rules = CustomizationManager.loadRules(projectFolderPath: project?.folderPath)
                        .filter { appState.isCustomizationEnabled($0.id) }
                    let skills = CustomizationManager.loadSkills(projectFolderPath: project?.folderPath)
                        .filter { appState.isCustomizationEnabled($0.id) }
                    VStack(alignment: .leading, spacing: 6) {
                        infoRow("Active Rules", "\(rules.count)")
                        infoRow("Active Skills", "\(skills.count)")
                        Button("Manage Skills & Rules...") {
                            appState.selectedSection = .customizations
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                    .padding(.vertical, 4)
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("Last Retrieved Chunks (\(retrieved.count))")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)

                    if retrieved.isEmpty {
                        Text("Send a message in a project with indexed documents to see retrieved chunks and similarity scores here.")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    } else {
                        ForEach(retrieved) { chunk in
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text(chunk.documentName)
                                        .font(.caption.weight(.semibold))
                                        .lineLimit(1)
                                    Spacer()
                                    Text(String(format: "%.0f%%", chunk.score * 100))
                                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(Color.green.opacity(0.18), in: Capsule())
                                        .foregroundStyle(.green)
                                }
                                Text("Chunk #\(chunk.chunkIndex + 1)")
                                    .font(.caption2)
                                    .foregroundStyle(.tertiary)
                                Text(chunk.content)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(5)
                                    .textSelection(.enabled)
                            }
                            .padding(10)
                            .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
                        }
                    }
                }
            }
            .padding(14)
        }
    }

    // MARK: - Tools Tab

    private var toolsTab: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("Agent Tools")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Read-Only") {
                        conversation.enabledToolNames = Set(
                            ToolRegistry.allTools.filter { !$0.requiresApproval }.map(\.name)
                        )
                        try? modelContext.save()
                    }
                    .font(.caption)
                    .buttonStyle(.link)

                    Button("Clear") {
                        conversation.enabledToolNames = []
                        try? modelContext.save()
                    }
                    .font(.caption)
                    .buttonStyle(.link)
                }

                Text("Enable local tools for models that support Ollama tool calling (e.g., qwen2.5, llama3.1+, mistral).")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)

                ForEach(ToolRegistry.allTools) { tool in
                    let isOn = Binding<Bool>(
                        get: { conversation.enabledToolNames.contains(tool.name) },
                        set: { enabled in
                            var current = conversation.enabledToolNames
                            if enabled {
                                current.insert(tool.name)
                            } else {
                                current.remove(tool.name)
                            }
                            conversation.enabledToolNames = current
                            try? modelContext.save()
                        }
                    )

                    VStack(alignment: .leading, spacing: 4) {
                        Toggle(isOn: isOn) {
                            HStack(spacing: 6) {
                                Image(systemName: tool.iconName)
                                    .font(.caption)
                                    .foregroundStyle(Color.accentColor)
                                Text(tool.displayName)
                                    .font(.subheadline.weight(.medium))
                                if tool.requiresApproval {
                                    Text("Approval")
                                        .font(.system(size: 9, weight: .semibold))
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 2)
                                        .background(Color.orange.opacity(0.18), in: Capsule())
                                        .foregroundStyle(.orange)
                                }
                            }
                        }
                        Text(tool.summary)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .padding(.leading, 22)
                    }
                    .padding(10)
                    .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
                }

                if let folder = conversation.project?.folderPath, !folder.isEmpty {
                    GroupBox("Linked Project Folder") {
                        Text(folder)
                            .font(.caption2.monospaced())
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                } else {
                    Button("Link Project Folder in Knowledge...") {
                        appState.selectedSection = .knowledge
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }
            .padding(14)
        }
    }

    // MARK: - API Inspector Tab

    private var apiInspectorTab: some View {
        let sortedLogs = conversation.requestLogs.sorted { $0.createdAt > $1.createdAt }
        return ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if sortedLogs.isEmpty {
                    Text("Send a message to inspect raw Ollama API payloads, token counts, and latency.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.top, 20)
                } else {
                    ForEach(sortedLogs) { log in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text("POST \(log.endpoint)")
                                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                Spacer()
                                Text(log.statusCode == 200 ? "200 OK" : "ERR \(log.statusCode)")
                                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                                    .foregroundStyle(log.statusCode == 200 ? .green : .red)
                            }

                            HStack(spacing: 10) {
                                Text(log.modelName)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                Spacer()
                                if let tps = log.tokensPerSecond {
                                    Text(String(format: "%.1f tok/s", tps))
                                        .font(.system(size: 10, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                }
                                Text("\(log.durationMs)ms")
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundStyle(.secondary)
                            }

                            if let p = log.promptTokens, let e = log.evalTokens {
                                Text("Prompt: \(p) tok • Eval: \(e) tok")
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundStyle(.tertiary)
                            }

                            DisclosureGroup("Request JSON") {
                                VStack(alignment: .trailing, spacing: 4) {
                                    Button("Copy JSON") {
                                        NSPasteboard.general.clearContents()
                                        NSPasteboard.general.setString(log.requestJSON, forType: .string)
                                    }
                                    .font(.caption2)
                                    .buttonStyle(.link)

                                    ScrollView(.horizontal) {
                                        Text(log.requestJSON)
                                            .font(.system(size: 10.5, design: .monospaced))
                                            .textSelection(.enabled)
                                    }
                                    .frame(maxHeight: 220)
                                }
                            }
                            .font(.caption)
                        }
                        .padding(10)
                        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 10))
                    }
                }
            }
            .padding(14)
        }
    }

    // MARK: - Info & DB Tab

    private var infoTab: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                GroupBox("Conversation") {
                    VStack(alignment: .leading, spacing: 6) {
                        infoRow("Messages (Active)", "\(conversation.activeBranchMessages().count)")
                        infoRow("Total Nodes (All Branches)", "\(conversation.messages.count)")
                        infoRow("API Requests Logged", "\(conversation.requestLogs.count)")
                        infoRow("Created", conversation.createdAt.formatted(date: .abbreviated, time: .shortened))
                    }
                    .padding(.vertical, 4)
                }

                GroupBox("SQLite Database") {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(DatabaseStore.databaseURL.path)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                        Button("Reveal Database in Finder") {
                            NSWorkspace.shared.activateFileViewerSelecting([DatabaseStore.databaseURL])
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                    .padding(.vertical, 4)
                }

                Button {
                    let markdown = exportConversationMarkdown()
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(markdown, forType: .string)
                } label: {
                    Label("Copy Conversation as Markdown", systemImage: "doc.on.doc")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }
            .padding(14)
        }
    }

    private func infoRow(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label).font(.caption).foregroundStyle(.secondary)
            Spacer()
            Text(value).font(.caption.monospaced())
        }
    }

    private func exportConversationMarkdown() -> String {
        var lines: [String] = ["# \(conversation.title)", ""]
        for msg in conversation.activeBranchMessages() {
            lines.append("## \(msg.role.rawValue.capitalized)")
            lines.append(msg.content)
            lines.append("")
        }
        return lines.joined(separator: "\n")
    }
}
