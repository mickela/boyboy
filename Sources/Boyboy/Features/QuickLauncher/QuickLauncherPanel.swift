import AppKit
import SwiftData
import SwiftUI

@MainActor
public final class QuickLauncherController {
    private var panel: NSPanel?
    private weak var appState: AppState?
    private var modelContainer: ModelContainer?

    public init() {}

    public func configure(appState: AppState, modelContainer: ModelContainer) {
        self.appState = appState
        self.modelContainer = modelContainer
    }

    public func toggle() {
        if let panel, panel.isVisible {
            hide()
        } else {
            show()
        }
    }

    public func show() {
        guard let appState, let modelContainer else { return }

        if panel == nil {
            let newPanel = KeyablePanel(
                contentRect: NSRect(x: 0, y: 0, width: 620, height: 420),
                styleMask: [.titled, .closable, .fullSizeContentView, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            newPanel.titleVisibility = .hidden
            newPanel.titlebarAppearsTransparent = true
            newPanel.isFloatingPanel = true
            newPanel.level = .floating
            newPanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            newPanel.isMovableByWindowBackground = true
            newPanel.backgroundColor = .clear
            newPanel.isOpaque = false
            newPanel.hasShadow = true

            let rootView = QuickLauncherView(
                onDismiss: { [weak self] in self?.hide() },
                onOpenInMainWindow: { [weak self] in
                    self?.hide()
                    NSApplication.shared.activate(ignoringOtherApps: true)
                }
            )
            .environment(appState)
            .modelContainer(modelContainer)
            .preferredColorScheme(appState.appearance.colorScheme)

            newPanel.contentView = NSHostingView(rootView: rootView)
            self.panel = newPanel
        }

        if let panel {
            if let screen = NSScreen.main {
                let frame = screen.visibleFrame
                let x = frame.midX - panel.frame.width / 2
                let y = frame.midY - panel.frame.height / 2 + 80
                panel.setFrameOrigin(NSPoint(x: x, y: y))
            }
            panel.makeKeyAndOrderFront(nil)
            NSApplication.shared.activate(ignoringOtherApps: true)
        }
    }

    public func hide() {
        panel?.orderOut(nil)
    }
}

private final class KeyablePanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

private struct QuickLauncherView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.modelContext) private var modelContext

    let onDismiss: () -> Void
    let onOpenInMainWindow: () -> Void

    @State private var prompt: String = ""
    @State private var selectedModel: String = ""
    @State private var responseText: String = ""
    @State private var lastPrompt: String = ""
    @State private var isStreaming: Bool = false
    @State private var streamTask: Task<Void, Never>?
    @FocusState private var isInputFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            // Top search/prompt bar
            HStack(spacing: 10) {
                Image(systemName: "sparkles")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Color.accentColor)

                TextField("Quick ask Boyboy... (Return to send, Esc to close)", text: $prompt)
                    .textFieldStyle(.plain)
                    .font(.system(size: 15))
                    .focused($isInputFocused)
                    .onSubmit { runQuickAsk() }

                if isStreaming {
                    Button {
                        streamTask?.cancel()
                        isStreaming = false
                    } label: {
                        Image(systemName: "stop.circle.fill")
                            .font(.title3)
                            .foregroundStyle(.red)
                    }
                    .buttonStyle(.plain)
                } else {
                    Button(action: runQuickAsk) {
                        Image(systemName: "arrow.up.circle.fill")
                            .font(.title3)
                            .foregroundStyle(prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? Color.secondary : Color.accentColor)
                    }
                    .buttonStyle(.plain)
                    .disabled(prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)

            Divider().opacity(0.35)

            // Response area
            if !responseText.isEmpty || isStreaming {
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        if responseText.isEmpty && isStreaming {
                            HStack(spacing: 8) {
                                ProgressView().controlSize(.small)
                                Text("Thinking with \(effectiveModel)...")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                        } else {
                            MarkdownRendererView(content: responseText)
                        }
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: .infinity)
            } else {
                VStack(spacing: 8) {
                    Text("Ask anything from anywhere with ⌥Space")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Text("Answers stream locally from Ollama and can be promoted into a saved conversation.")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            Divider().opacity(0.35)

            // Bottom bar: Model picker + Continue in Boyboy
            HStack(spacing: 10) {
                Menu {
                    ForEach(appState.installedModels) { model in
                        Button(model.name) {
                            selectedModel = model.name
                        }
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "cpu").font(.caption)
                        Text(effectiveModel.isEmpty ? "Select Model" : effectiveModel)
                            .font(.caption.weight(.medium))
                        Image(systemName: "chevron.down").font(.caption2)
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(Color.primary.opacity(0.07), in: Capsule())
                }
                .menuStyle(.borderlessButton)
                .fixedSize()

                Spacer()

                if !responseText.isEmpty && !isStreaming {
                    Button {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(responseText, forType: .string)
                    } label: {
                        Label("Copy", systemImage: "doc.on.doc")
                            .font(.caption)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Button {
                        promoteToConversation()
                    } label: {
                        Label("Continue in Boyboy", systemImage: "arrow.up.right.square")
                            .font(.caption)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }

                Button("Esc") {
                    onDismiss()
                }
                .keyboardShortcut(.escape, modifiers: [])
                .buttonStyle(.plain)
                .font(.caption2.monospaced())
                .foregroundStyle(.tertiary)
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 4))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
        }
        .background(.ultraThinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Color.primary.opacity(0.15), lineWidth: 1)
        )
        .onAppear {
            if selectedModel.isEmpty {
                selectedModel = appState.defaultModel.isEmpty ? (appState.installedModels.first?.name ?? "") : appState.defaultModel
            }
            isInputFocused = true
        }
    }

    private var effectiveModel: String {
        selectedModel.isEmpty ? appState.defaultModel : selectedModel
    }

    private func runQuickAsk() {
        let trimmed = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !effectiveModel.isEmpty else { return }

        streamTask?.cancel()
        lastPrompt = trimmed
        prompt = ""
        responseText = ""
        isStreaming = true

        let client = appState.ollamaClient
        let model = effectiveModel
        let payload = [OllamaChatMessagePayload(role: "user", content: trimmed)]

        streamTask = Task {
            do {
                let stream = await client.streamChat(model: model, messages: payload, parameters: .default)
                for try await event in stream {
                    switch event {
                    case .token(let chunk):
                        responseText += chunk
                    default:
                        break
                    }
                }
            } catch {
                if !Task.isCancelled {
                    responseText = "Error: \(error.localizedDescription)"
                }
            }
            isStreaming = false
        }
    }

    private func promoteToConversation() {
        let conv = appState.createConversation(context: modelContext)
        conv.modelName = effectiveModel
        if !lastPrompt.isEmpty {
            conv.title = String(lastPrompt.prefix(48))
            let userMsg = Message(role: .user, content: lastPrompt, conversation: conv)
            modelContext.insert(userMsg)
            let assistantMsg = Message(
                role: .assistant,
                content: responseText,
                parentID: userMsg.id,
                modelName: effectiveModel,
                conversation: conv
            )
            modelContext.insert(assistantMsg)
            conv.activeLeafID = assistantMsg.id
            conv.updatedAt = .now
            try? modelContext.save()
        }
        responseText = ""
        lastPrompt = ""
        onOpenInMainWindow()
    }
}
