import SwiftData
import SwiftUI

public struct SidebarView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.modelContext) private var modelContext

    @Query(sort: \Project.updatedAt, order: .reverse) private var projects: [Project]
    @Query private var automations: [Automation]
    @Query private var knowledgeDocuments: [KnowledgeDocument]

    @State private var showNewProjectAlert = false
    @State private var newProjectName = ""
    @State private var renamingConversation: Conversation?
    @State private var renameDraft = ""
    @State private var hoveredNavSection: SidebarSection?
    @State private var hoveredConversationID: UUID?

    public init() {}

    public var body: some View {
        @Bindable var state = appState

        VStack(spacing: 0) {
            // Top primary action + nav items (AGY-style)
            VStack(spacing: 4) {
                Button {
                    appState.createConversation(context: modelContext)
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "plus")
                            .font(.system(size: 13, weight: .semibold))
                        Text("New Conversation")
                            .font(.system(size: 13, weight: .medium))
                        Spacer()
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 8))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(Color.primary.opacity(0.1), lineWidth: 1)
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.bottom, 6)

                sidebarNavButton(
                    title: "Knowledge",
                    icon: "books.vertical",
                    section: .knowledge,
                    badge: knowledgeDocuments.isEmpty ? nil : "\(knowledgeDocuments.count)"
                )
                sidebarNavButton(
                    title: "Skills & Rules",
                    icon: "wand.and.stars",
                    section: .customizations,
                    badge: nil
                )
                sidebarNavButton(
                    title: "Automations",
                    icon: "clock.arrow.2.circlepath",
                    section: .automations,
                    badge: enabledAutomationsCount > 0 ? "\(enabledAutomationsCount)" : nil
                )
                sidebarNavButton(
                    title: "Models",
                    icon: "cpu",
                    section: .models,
                    badge: appState.installedModels.isEmpty ? nil : "\(appState.installedModels.count)"
                )
                sidebarNavButton(
                    title: "Presets",
                    icon: "slider.horizontal.3",
                    section: .presets,
                    badge: nil
                )
            }
            .padding(.horizontal, 12)
            .padding(.top, 12)
            .padding(.bottom, 8)

            // Search box
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextField("Search conversations...", text: $state.searchText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                if !state.searchText.isEmpty {
                    Button {
                        state.searchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 7))
            .padding(.horizontal, 12)
            .padding(.bottom, 10)

            Divider().opacity(0.35)

            // Projects & nested conversations (AGY-style)
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        Text("Projects")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button {
                            showNewProjectAlert = true
                        } label: {
                            Image(systemName: "folder.badge.plus")
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .help("New Project")
                    }
                    .padding(.horizontal, 14)
                    .padding(.top, 10)

                    ForEach(projects) { project in
                        projectGroup(project)
                    }
                }
                .padding(.bottom, 16)
            }

            Divider().opacity(0.35)

            // Footer: Settings + Ollama status dot (AGY-style)
            HStack {
                Button {
                    appState.selectedSection = .settings
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "gearshape")
                            .font(.system(size: 13))
                        Text("Settings")
                            .font(.system(size: 13))
                        Spacer()
                    }
                    .padding(.vertical, 4)
                    .padding(.horizontal, 6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        appState.selectedSection == .settings ? Color.primary.opacity(0.1) : Color.clear,
                        in: RoundedRectangle(cornerRadius: 6)
                    )
                    .contentShape(Rectangle())
                    .foregroundStyle(appState.selectedSection == .settings ? Color.primary : Color.secondary)
                }
                .buttonStyle(.plain)

                Button {
                    Task { await appState.refreshOllama() }
                } label: {
                    HStack(spacing: 5) {
                        Circle()
                            .fill(appState.connectionStatus.isConnected ? Color.green : Color.orange)
                            .frame(width: 7, height: 7)
                        Text(appState.connectionStatus.isConnected ? "Ollama" : "Offline")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 4)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Click to refresh Ollama connection")
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
        }
        .alert("New Project", isPresented: $showNewProjectAlert) {
            TextField("Project name", text: $newProjectName)
            Button("Cancel", role: .cancel) { newProjectName = "" }
            Button("Create") {
                let trimmed = newProjectName.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { return }
                let project = Project(name: trimmed)
                modelContext.insert(project)
                try? modelContext.save()
                newProjectName = ""
            }
        }
        .alert(
            "Rename Conversation",
            isPresented: Binding(
                get: { renamingConversation != nil },
                set: { if !$0 { renamingConversation = nil } }
            )
        ) {
            TextField("Title", text: $renameDraft)
            Button("Cancel", role: .cancel) { renamingConversation = nil }
            Button("Save") {
                if let conv = renamingConversation {
                    let trimmed = renameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty {
                        conv.title = trimmed
                        try? modelContext.save()
                    }
                }
                renamingConversation = nil
            }
        }
    }

    private var enabledAutomationsCount: Int {
        automations.filter(\.isEnabled).count
    }

    private func sidebarNavButton(
        title: String,
        icon: String,
        section: SidebarSection,
        badge: String?
    ) -> some View {
        let isSelected = appState.selectedSection == section
        let isHovered = hoveredNavSection == section
        return Button {
            appState.selectedSection = section
        } label: {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 13))
                    .frame(width: 18)
                Text(title)
                    .font(.system(size: 13))
                Spacer()
                if let badge {
                    Text(badge)
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.primary.opacity(0.07), in: Capsule())
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                isSelected ? Color.primary.opacity(0.11) : (isHovered ? Color.primary.opacity(0.06) : Color.clear),
                in: RoundedRectangle(cornerRadius: 7)
            )
            .foregroundStyle(isSelected ? Color.primary : Color.secondary)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            hoveredNavSection = hovering ? section : (hoveredNavSection == section ? nil : hoveredNavSection)
        }
    }

    private func projectGroup(_ project: Project) -> some View {
        let filtered = filteredConversations(for: project)
        return VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Image(systemName: project.iconName)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                Text(project.name)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer()
                Button {
                    appState.createConversation(in: project, context: modelContext)
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
                .help("New conversation in \(project.name)")
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 2)
            .contextMenu {
                Button("New Conversation") {
                    appState.createConversation(in: project, context: modelContext)
                }
                if projects.count > 1 {
                    Divider()
                    Button("Delete Project", role: .destructive) {
                        modelContext.delete(project)
                        try? modelContext.save()
                    }
                }
            }

            if filtered.isEmpty && appState.searchText.isEmpty {
                Text("No conversations")
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
                    .padding(.leading, 32)
                    .padding(.vertical, 2)
            } else {
                ForEach(filtered) { conversation in
                    conversationRow(conversation)
                }
            }
        }
    }

    private func conversationRow(_ conversation: Conversation) -> some View {
        let isSelected = appState.selectedSection == .chat && appState.selectedConversationID == conversation.id
        let isHovered = hoveredConversationID == conversation.id
        return Button {
            appState.selectedConversationID = conversation.id
            appState.selectedSection = .chat
        } label: {
            HStack(spacing: 6) {
                if appState.isStreaming(conversation.id) {
                    ProgressView()
                        .controlSize(.mini)
                } else if conversation.isPinned {
                    Image(systemName: "pin.fill")
                        .font(.system(size: 9))
                        .foregroundStyle(Color.accentColor)
                }
                Text(conversation.title)
                    .font(.system(size: 12.5))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 4)
                Text(compactRelativeTime(conversation.updatedAt))
                    .font(.system(size: 10.5))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                isSelected ? Color.primary.opacity(0.12) : (isHovered ? Color.primary.opacity(0.06) : Color.clear),
                in: RoundedRectangle(cornerRadius: 7)
            )
            .foregroundStyle(isSelected ? Color.primary : Color.secondary)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 10)
        .onHover { hovering in
            hoveredConversationID = hovering ? conversation.id : (hoveredConversationID == conversation.id ? nil : hoveredConversationID)
        }
        .contextMenu {
            Button(conversation.isPinned ? "Unpin" : "Pin") {
                conversation.isPinned.toggle()
                try? modelContext.save()
            }
            Button("Rename") {
                renamingConversation = conversation
                renameDraft = conversation.title
            }
            Divider()
            Button("Delete", role: .destructive) {
                appState.deleteConversation(conversation, context: modelContext)
            }
        }
    }

    private func filteredConversations(for project: Project) -> [Conversation] {
        let query = appState.searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let sorted = project.sortedConversations
        guard !query.isEmpty else { return sorted }
        return sorted.filter { conv in
            conv.title.lowercased().contains(query)
                || conv.messages.contains(where: { $0.content.lowercased().contains(query) })
        }
    }

    private func compactRelativeTime(_ date: Date) -> String {
        let seconds = Int(Date().timeIntervalSince(date))
        if seconds < 60 { return "now" }
        let minutes = seconds / 60
        if minutes < 60 { return "\(minutes)m" }
        let hours = minutes / 60
        if hours < 24 { return "\(hours)h" }
        let days = hours / 24
        return "\(days)d"
    }
}
