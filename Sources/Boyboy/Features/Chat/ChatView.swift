import AppKit
import PDFKit
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

public struct ChatView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.modelContext) private var modelContext

    @Bindable public var conversation: Conversation

    @State private var composerText: String = ""
    @State private var pendingAttachments: [MessageAttachment] = []
    @State private var editingMessageID: UUID?
    @State private var editingDraft: String = ""
    @State private var showFileImporter = false
    @State private var isDropTargeted = false

    public init(conversation: Conversation) {
        self.conversation = conversation
    }

    private var activeMessages: [Message] {
        conversation.activeBranchMessages()
    }

    private var isStreaming: Bool {
        appState.isStreaming(conversation.id)
    }

    public var body: some View {
        VStack(spacing: 0) {
            if appState.isCompareMode {
                CompareView(initialModelA: conversation.modelName)
            } else {
                // Message feed
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 20) {
                            if activeMessages.isEmpty {
                                emptyConversationState
                            } else {
                                ForEach(activeMessages) { message in
                                    MessageRowView(
                                        message: message,
                                        conversation: conversation,
                                        isStreaming: isStreaming && message.id == activeMessages.last?.id && message.role == .assistant,
                                        isEditing: editingMessageID == message.id,
                                        editingDraft: $editingDraft,
                                        onStartEdit: {
                                            editingMessageID = message.id
                                            editingDraft = message.content
                                        },
                                        onCancelEdit: {
                                            editingMessageID = nil
                                            editingDraft = ""
                                        },
                                        onCommitEdit: {
                                            let draft = editingDraft
                                            editingMessageID = nil
                                            editingDraft = ""
                                            appState.editAndResend(
                                                message: message,
                                                newContent: draft,
                                                in: conversation,
                                                context: modelContext
                                            )
                                        },
                                        onRegenerate: {
                                            appState.regenerate(
                                                assistantMessage: message,
                                                in: conversation,
                                                context: modelContext
                                            )
                                        },
                                        onSelectSibling: { siblingID in
                                            conversation.activeLeafID = conversation.latestDescendant(from: siblingID)
                                            try? modelContext.save()
                                        }
                                    )
                                    .id(message.id)
                                }
                            }
                            Color.clear.frame(height: 16).id("bottom-anchor")
                        }
                        .padding(.horizontal, 28)
                        .padding(.vertical, 24)
                        .frame(maxWidth: 820)
                        .frame(maxWidth: .infinity)
                    }
                    .defaultScrollAnchor(.bottom)
                    .onAppear {
                        Task { @MainActor in
                            proxy.scrollTo("bottom-anchor", anchor: .bottom)
                        }
                    }
                    .onChange(of: conversation.id) { _, _ in
                        Task { @MainActor in
                            proxy.scrollTo("bottom-anchor", anchor: .bottom)
                        }
                    }
                    .onChange(of: activeMessages.last?.content) { _, _ in
                        withAnimation(.easeOut(duration: 0.15)) {
                            proxy.scrollTo("bottom-anchor", anchor: .bottom)
                        }
                    }
                    .onChange(of: activeMessages.count) { _, _ in
                        withAnimation(.easeOut(duration: 0.15)) {
                            proxy.scrollTo("bottom-anchor", anchor: .bottom)
                        }
                    }
                }

                // Inline Tool Approval Card (for sensitive tools like run_shell)
                if let pending = appState.pendingToolApproval,
                   pending.conversationID == conversation.id {
                    toolApprovalCard(pending)
                        .padding(.horizontal, 24)
                        .padding(.top, 8)
                }

                // Floating rounded pill composer (AGY-style)
                composerBar
                    .padding(.horizontal, 24)
                    .padding(.bottom, 16)
                    .padding(.top, 8)
            }
        }
        .onDrop(of: [.fileURL, .image], isTargeted: $isDropTargeted) { providers in
            handleDrop(providers: providers)
        }
        .overlay {
            if isDropTargeted {
                RoundedRectangle(cornerRadius: 16)
                    .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 2, dash: [8]))
                    .background(Color.accentColor.opacity(0.08))
                    .overlay {
                        Label("Drop images or text/PDF files to attach", systemImage: "arrow.down.doc")
                            .font(.headline)
                            .padding(16)
                            .background(.ultraThinMaterial, in: Capsule())
                    }
                    .padding(16)
            }
        }
        .fileImporter(
            isPresented: $showFileImporter,
            allowedContentTypes: [.image, .pdf, .plainText, .sourceCode, .json],
            allowsMultipleSelection: true
        ) { result in
            if case .success(let urls) = result {
                for url in urls {
                    attachFile(at: url)
                }
            }
        }
        .toolbar {
            ToolbarItem(placement: .navigation) {
                HStack(spacing: 6) {
                    Text(conversation.project?.name ?? "General")
                        .foregroundStyle(.secondary)
                    Text("/")
                        .foregroundStyle(.tertiary)
                    Text(conversation.title)
                        .fontWeight(.medium)
                        .lineLimit(1)
                }
                .font(.system(size: 13))
                .padding(.horizontal, 10)
            }

            ToolbarItemGroup(placement: .primaryAction) {
                if let project = conversation.project,
                   project.ragEnabled,
                   !project.knowledgeDocuments.isEmpty {
                    Button {
                        appState.showInspector = true
                    } label: {
                        Label("RAG • \(project.knowledgeDocuments.count)", systemImage: "books.vertical.fill")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.green)
                    }
                    .help("Project Knowledge RAG is active for this chat")
                }

                if !conversation.enabledToolNames.isEmpty {
                    Button {
                        appState.showInspector = true
                    } label: {
                        Label("Tools • \(conversation.enabledToolNames.count)", systemImage: "wrench.and.screwdriver.fill")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.purple)
                    }
                    .help("Agent tools are enabled for this chat")
                }

                Button {
                    appState.isCompareMode.toggle()
                } label: {
                    Label("Compare", systemImage: "rectangle.split.2x1")
                }
                .help("Side-by-side model comparison playground")

                Button {
                    appState.showInspector.toggle()
                } label: {
                    Image(systemName: "sidebar.right")
                        .foregroundStyle(appState.showInspector ? Color.accentColor : .secondary)
                }
                .help("Toggle Developer Inspector (⌘⌥I)")
            }
        }
    }

    // MARK: - Tool Approval Card

    private func toolApprovalCard(_ pending: PendingToolApproval) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.shield.fill")
                    .foregroundStyle(.orange)
                Text("Tool Approval Required: \(pending.toolCall.function.name)")
                    .font(.subheadline.weight(.semibold))
                Spacer()
            }

            Text(pending.description)
                .font(.system(size: 12, design: .monospaced))
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
                .textSelection(.enabled)

            HStack {
                Spacer()
                Button("Deny", role: .destructive) {
                    appState.resolveToolApproval(approved: false)
                }
                .buttonStyle(.bordered)

                Button("Approve & Run") {
                    appState.resolveToolApproval(approved: true)
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(14)
        .background(Color.orange.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(Color.orange.opacity(0.35), lineWidth: 1)
        )
        .frame(maxWidth: 820)
        .frame(maxWidth: .infinity)
    }

    // MARK: - Empty State

    private var emptyConversationState: some View {
        VStack(spacing: 14) {
            Spacer().frame(height: 60)
            if let mark = NSImage(named: "AppIconMark") {
                Image(nsImage: mark)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 56, height: 56)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .shadow(color: .black.opacity(0.12), radius: 6, y: 3)
            } else {
                Image(systemName: "sparkles")
                    .font(.system(size: 32))
                    .foregroundStyle(.secondary)
            }
            Text("Start a conversation in \(conversation.project?.name ?? "Boyboy")")
                .font(.title3.weight(.semibold))
            Text(
                conversation.modelName.isEmpty
                    ? "Select an installed Ollama model below to begin."
                    : "Using \(conversation.modelName) • Temp \(String(format: "%.2f", conversation.temperature))"
            )
            .font(.subheadline)
            .foregroundStyle(.secondary)

            if !appState.connectionStatus.isConnected {
                Button("Reconnect to Ollama") {
                    Task { await appState.refreshOllama() }
                }
                .buttonStyle(.borderedProminent)
                .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Floating Composer

    private var composerBar: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !pendingAttachments.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(pendingAttachments) { item in
                            HStack(spacing: 6) {
                                Image(systemName: item.isImage ? "photo" : "doc.text")
                                    .font(.caption)
                                Text(item.filename)
                                    .font(.caption)
                                    .lineLimit(1)
                                Button {
                                    pendingAttachments.removeAll { $0.id == item.id }
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Color.primary.opacity(0.08), in: Capsule())
                        }
                    }
                }
                .padding(.horizontal, 4)
            }

            VStack(spacing: 8) {
                TextField("Ask anything... (Return to send)", text: $composerText, axis: .vertical)
                    .textFieldStyle(.plain)
                    .font(.system(size: 14))
                    .lineLimit(1...8)
                    .onSubmit {
                        if !NSEvent.modifierFlags.contains(.shift) {
                            submitPrompt()
                        }
                    }
                    .padding(.horizontal, 4)
                    .padding(.top, 4)

                HStack(spacing: 10) {
                    Button {
                        showFileImporter = true
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 13, weight: .semibold))
                            .frame(width: 26, height: 26)
                            .background(Color.primary.opacity(0.08), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .help("Attach image, PDF, or text file")

                    // Inline Model Picker (AGY-style)
                    Menu {
                        if appState.installedModels.isEmpty {
                            Text("No Ollama models found")
                        } else {
                            ForEach(appState.installedModels) { model in
                                Button {
                                    conversation.modelName = model.name
                                    try? modelContext.save()
                                } label: {
                                    HStack {
                                        Text(model.name)
                                        if conversation.modelName == model.name {
                                            Image(systemName: "checkmark")
                                        }
                                    }
                                }
                            }
                        }
                        Divider()
                        Button("Refresh Models") {
                            Task { await appState.refreshOllama() }
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "cpu")
                                .font(.system(size: 11))
                            Text(conversation.modelName.isEmpty ? "Select Model" : conversation.modelName)
                                .font(.system(size: 12, weight: .medium))
                                .lineLimit(1)
                            Image(systemName: "chevron.down")
                                .font(.system(size: 9))
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(Color.primary.opacity(0.06), in: Capsule())
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()

                    // One-click Web Search toggle right in the composer
                    let webEnabled = conversation.enabledToolNames.contains("web_search")
                    Button {
                        var tools = conversation.enabledToolNames
                        if webEnabled {
                            tools.remove("web_search")
                        } else {
                            tools.insert("web_search")
                            tools.insert("fetch_url")
                        }
                        conversation.enabledToolNames = tools
                        try? modelContext.save()
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "globe")
                                .font(.system(size: 11))
                            Text("Web")
                                .font(.system(size: 12, weight: .medium))
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(
                            webEnabled ? Color.accentColor.opacity(0.18) : Color.primary.opacity(0.06),
                            in: Capsule()
                        )
                        .foregroundStyle(webEnabled ? Color.accentColor : Color.secondary)
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .help(webEnabled ? "Web search enabled (click to disable)" : "Enable live web search for this chat")

                    // One-click Local Agent toggle (filesystem + shell tools)
                    let agentEnabled = ToolRegistry.agentToolNames.isSubset(of: conversation.enabledToolNames)
                    Button {
                        var tools = conversation.enabledToolNames
                        if agentEnabled {
                            tools.subtract(ToolRegistry.agentToolNames)
                        } else {
                            tools.formUnion(ToolRegistry.agentToolNames)
                        }
                        conversation.enabledToolNames = tools
                        try? modelContext.save()
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "wrench.and.screwdriver")
                                .font(.system(size: 11))
                            Text("Agent")
                                .font(.system(size: 12, weight: .medium))
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(
                            agentEnabled ? Color.purple.opacity(0.18) : Color.primary.opacity(0.06),
                            in: Capsule()
                        )
                        .foregroundStyle(agentEnabled ? Color.purple : Color.secondary)
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .help(agentEnabled ? "Local Mac agent tools enabled (click to disable)" : "Enable local filesystem & shell agent tools")

                    Spacer()

                    if conversation.jsonMode {
                        Text("JSON")
                            .font(.system(size: 10, weight: .semibold, design: .monospaced))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(Color.orange.opacity(0.2), in: Capsule())
                            .foregroundStyle(.orange)
                    }

                    Button {
                        appState.showInspector = true
                    } label: {
                        Text("T \(String(format: "%.1f", conversation.temperature))")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Color.primary.opacity(0.05), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .help("Open parameters inspector")

                    if isStreaming {
                        Button {
                            appState.stopStreaming(conversationID: conversation.id)
                        } label: {
                            Image(systemName: "stop.fill")
                                .font(.system(size: 11))
                                .foregroundStyle(.white)
                                .frame(width: 28, height: 28)
                                .background(Color.red, in: Circle())
                        }
                        .buttonStyle(.plain)
                        .help("Stop generating")
                    } else {
                        Button(action: submitPrompt) {
                            Image(systemName: "arrow.up")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(.white)
                                .frame(width: 28, height: 28)
                                .background(
                                    canSend ? Color.accentColor : Color.secondary.opacity(0.35),
                                    in: Circle()
                                )
                        }
                        .buttonStyle(.plain)
                        .disabled(!canSend)
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(Color.primary.opacity(0.05))
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(Color.primary.opacity(0.12), lineWidth: 1)
            )
        }
        .frame(maxWidth: 820)
        .frame(maxWidth: .infinity)
    }

    private var canSend: Bool {
        !composerText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !pendingAttachments.isEmpty
    }

    private func submitPrompt() {
        guard canSend else { return }
        let text = composerText
        let files = pendingAttachments
        composerText = ""
        pendingAttachments = []
        appState.sendMessage(text: text, attachments: files, in: conversation, context: modelContext)
    }

    // MARK: - Attachments

    private func handleDrop(providers: [NSItemProvider]) -> Bool {
        var handled = false
        for provider in providers {
            if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                handled = true
                provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                    if let data = item as? Data, let url = URL(dataRepresentation: data, relativeTo: nil) {
                        Task { @MainActor in
                            attachFile(at: url)
                        }
                    } else if let url = item as? URL {
                        Task { @MainActor in
                            attachFile(at: url)
                        }
                    }
                }
            }
        }
        return handled
    }

    private func attachFile(at url: URL) {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }

        guard let data = try? Data(contentsOf: url) else { return }
        let ext = url.pathExtension.lowercased()
        let isImage = ["png", "jpg", "jpeg", "webp", "gif", "heic"].contains(ext)

        var extractedText: String?
        if !isImage {
            if ext == "pdf", let pdf = PDFDocument(url: url) {
                extractedText = (0..<pdf.pageCount).compactMap { pdf.page(at: $0)?.string }.joined(separator: "\n")
            } else {
                extractedText = String(data: data, encoding: .utf8)
            }
        }

        let attachment = MessageAttachment(
            filename: url.lastPathComponent,
            mimeType: isImage ? "image/\(ext)" : "text/plain",
            isImage: isImage,
            data: data,
            extractedText: extractedText
        )
        pendingAttachments.append(attachment)
    }
}

// MARK: - Message Row View

private struct MessageRowView: View {
    @Environment(AppState.self) private var appState
    let message: Message
    let conversation: Conversation
    let isStreaming: Bool
    let isEditing: Bool
    @Binding var editingDraft: String

    let onStartEdit: () -> Void
    let onCancelEdit: () -> Void
    let onCommitEdit: () -> Void
    let onRegenerate: () -> Void
    let onSelectSibling: (UUID) -> Void

    @State private var showThinking = false
    @State private var showToolOutput = false
    @State private var copied = false

    private var decodedToolCalls: [OllamaToolCall] {
        guard let data = message.toolCallsJSON,
              let calls = try? JSONDecoder().decode([OllamaToolCall].self, from: data) else {
            return []
        }
        return calls
    }

    private var copyableText: String {
        var parts: [String] = []
        if !decodedToolCalls.isEmpty {
            let callsText = decodedToolCalls
                .map { "\($0.function.name)(\($0.argumentsSummary))" }
                .joined(separator: "\n")
            parts.append(callsText)
        }
        let trimmedContent = message.content.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedContent.isEmpty {
            parts.append(message.content)
        }
        return parts.joined(separator: "\n\n")
    }

    private var siblings: [Message] {
        conversation.siblings(of: message)
    }

    private var siblingIndex: Int {
        siblings.firstIndex(where: { $0.id == message.id }) ?? 0
    }

    var body: some View {
        VStack(alignment: message.role == .user ? .trailing : .leading, spacing: 6) {
            if message.role == .user {
                userBubble
            } else if message.role == .tool {
                toolResultCard
            } else {
                assistantBlock
            }

            // Action & metadata footer
            HStack(spacing: 10) {
                if message.role == .user {
                    Spacer()
                }

                // Branch switcher (< 1/2 >)
                if siblings.count > 1 {
                    HStack(spacing: 4) {
                        Button {
                            if siblingIndex > 0 {
                                onSelectSibling(siblings[siblingIndex - 1].id)
                            }
                        } label: {
                            Image(systemName: "chevron.left").font(.caption2)
                        }
                        .buttonStyle(.plain)
                        .disabled(siblingIndex == 0)

                        Text("\(siblingIndex + 1)/\(siblings.count)")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.secondary)

                        Button {
                            if siblingIndex < siblings.count - 1 {
                                onSelectSibling(siblings[siblingIndex + 1].id)
                            }
                        } label: {
                            Image(systemName: "chevron.right").font(.caption2)
                        }
                        .buttonStyle(.plain)
                        .disabled(siblingIndex >= siblings.count - 1)
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.primary.opacity(0.05), in: Capsule())
                }

                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(copyableText, forType: .string)
                    copied = true
                    Task {
                        try? await Task.sleep(for: .seconds(1.2))
                        copied = false
                    }
                } label: {
                    Image(systemName: copied ? "checkmark" : "doc.on.doc")
                        .font(.system(size: 11))
                }
                .buttonStyle(.plain)
                .foregroundStyle(copied ? .green : .secondary)
                .help("Copy message")

                if message.role == .user && !isEditing {
                    Button(action: onStartEdit) {
                        Image(systemName: "pencil")
                            .font(.system(size: 11))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .help("Edit and branch")
                }

                if message.role == .assistant && !isStreaming {
                    Button(action: onRegenerate) {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 11))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .help("Regenerate response")
                }

                if let tps = message.tokensPerSecond {
                    Text(String(format: "%.1f tok/s", tps))
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.tertiary)
                }

                if let evalTokens = message.evalTokens {
                    Text("\(evalTokens) tok")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.tertiary)
                }

                Text(message.createdAt, style: .relative)
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)

                if message.role != .user {
                    Spacer()
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: message.role == .user ? .trailing : .leading)
    }

    private var userBubble: some View {
        VStack(alignment: .trailing, spacing: 8) {
            if isEditing {
                VStack(alignment: .trailing, spacing: 8) {
                    TextEditor(text: $editingDraft)
                        .font(.system(size: 14))
                        .frame(minHeight: 64, maxHeight: 160)
                        .padding(8)
                        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))
                    HStack {
                        Button("Cancel", action: onCancelEdit)
                            .buttonStyle(.bordered)
                        Button("Save & Send", action: onCommitEdit)
                            .buttonStyle(.borderedProminent)
                    }
                }
                .frame(maxWidth: 560)
            } else {
                if !message.attachments.isEmpty {
                    HStack(spacing: 6) {
                        ForEach(message.attachments) { item in
                            Label(item.filename, systemImage: item.isImage ? "photo" : "doc.text")
                                .font(.caption)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(Color.primary.opacity(0.08), in: Capsule())
                        }
                    }
                }
                Text(message.content)
                    .font(appState.chatFontFamily.font(size: CGFloat(appState.chatFontSize)))
                    .lineSpacing(CGFloat(appState.chatLineSpacing))
                    .textSelection(.enabled)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(Color.accentColor.opacity(0.18))
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .frame(maxWidth: 600, alignment: .trailing)
            }
        }
    }

    private var assistantBlock: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let model = message.modelName, !model.isEmpty {
                HStack(spacing: 6) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 11))
                        .foregroundStyle(Color.accentColor)
                    Text(model)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.secondary)
                    if isStreaming {
                        ProgressView()
                            .controlSize(.mini)
                    }
                }
            }

            if !message.thinkingContent.isEmpty {
                DisclosureGroup(isExpanded: $showThinking) {
                    Text(message.thinkingContent)
                        .font(.system(size: 12.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
                } label: {
                    Label("Reasoning", systemImage: "brain")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                }
            }

            if !decodedToolCalls.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(decodedToolCalls) { call in
                        let callText = "\(call.function.name)(\(call.argumentsSummary))"
                        HStack(spacing: 6) {
                            Image(systemName: "wrench.and.screwdriver")
                                .font(.caption2)
                                .foregroundStyle(.purple)
                            Text(callText)
                                .font(.system(size: 11.5, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .textSelection(.enabled)
                                .lineLimit(3)
                            Spacer(minLength: 4)
                            Button {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(callText, forType: .string)
                            } label: {
                                Image(systemName: "doc.on.doc")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                            .help("Copy tool call")
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Color.purple.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
                    }
                }
            }

            if message.content.isEmpty && isStreaming {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text("Generating...")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            } else if !message.content.isEmpty {
                MarkdownRendererView(content: message.content)

                if !isStreaming {
                    let detectedFiles = LocalFilePathExtractor.extractExistingFiles(from: message.content)
                    if !detectedFiles.isEmpty {
                        DetectedFileCardsView(files: detectedFiles)
                            .padding(.top, 4)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var toolResultCard: some View {
        let detectedFiles = LocalFilePathExtractor.extractExistingFiles(from: message.content)
        return VStack(alignment: .leading, spacing: 6) {
            DisclosureGroup(isExpanded: $showToolOutput) {
                ScrollView {
                    Text(message.content)
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 220)
                .padding(8)
                .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "terminal.fill")
                        .font(.caption)
                        .foregroundStyle(.purple)
                    Text("Tool Output: \(message.toolName ?? "tool")")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                    Text("(\(message.content.count) chars)")
                        .font(.caption2.monospaced())
                        .foregroundStyle(.tertiary)
                }
            }
            .padding(10)
            .background(Color.purple.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(Color.purple.opacity(0.18), lineWidth: 1)
            )

            if !detectedFiles.isEmpty {
                DetectedFileCardsView(files: detectedFiles)
            }
        }
    }
}
