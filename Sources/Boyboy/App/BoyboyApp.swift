import AppKit
import SwiftData
import SwiftUI

@main
public struct BoyboyApp: App {
    @State private var appState = AppState()
    @State private var scheduler = AutomationScheduler()
    @State private var hotKeyManager = GlobalHotKeyManager()
    @State private var quickLauncher = QuickLauncherController()

    private let modelContainer: ModelContainer

    public init() {
        do {
            self.modelContainer = try DatabaseStore.makeContainer()
        } catch {
            fatalError("Failed to initialize Boyboy SQLite database: \(error)")
        }

        // Ensure macOS brings the window to front and displays the Boyboy Dock icon immediately
        NSApplication.shared.setActivationPolicy(.regular)
        if let appIcon = NSImage(named: "AppIconMark") ?? NSImage(named: "AppIcon") {
            NSApplication.shared.applicationIconImage = appIcon
        }
    }

    public var body: some Scene {
        WindowGroup("Boyboy") {
            RootContentView()
                .environment(appState)
                .environment(scheduler)
                .modelContainer(modelContainer)
                .preferredColorScheme(appState.appearance.colorScheme)
                .frame(minWidth: 960, minHeight: 620)
                .task {
                    DatabaseStore.seedDefaultsIfNeeded(context: modelContainer.mainContext)
                    NotificationService.shared.configure()
                    if appState.notificationsEnabled {
                        NotificationService.shared.requestPermission()
                    }
                    quickLauncher.configure(appState: appState, modelContainer: modelContainer)
                    if appState.quickLauncherEnabled {
                        hotKeyManager.registerOptionSpace {
                            quickLauncher.toggle()
                        }
                    }
                    await appState.refreshOllama()
                    scheduler.start(modelContainer: modelContainer, ollamaClient: appState.ollamaClient, appState: appState)
                }
                .onChange(of: appState.quickLauncherEnabled) { _, enabled in
                    if enabled {
                        hotKeyManager.registerOptionSpace {
                            quickLauncher.toggle()
                        }
                    } else {
                        hotKeyManager.unregister()
                    }
                }
        }
        .windowStyle(.titleBar)
        .windowToolbarStyle(.unified(showsTitle: false))
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("New Conversation") {
                    appState.createConversation(context: modelContainer.mainContext)
                }
                .keyboardShortcut("n", modifiers: .command)
            }

            CommandGroup(after: .sidebar) {
                Button("Toggle Developer Inspector") {
                    appState.showInspector.toggle()
                }
                .keyboardShortcut("i", modifiers: [.command, .option])

                Button("Toggle Compare Playground") {
                    appState.isCompareMode.toggle()
                }
                .keyboardShortcut("k", modifiers: [.command, .shift])

                Button("Quick Ask Launcher") {
                    quickLauncher.toggle()
                }
                .keyboardShortcut(" ", modifiers: [.option])
            }
        }

        MenuBarExtra("Boyboy", systemImage: "sparkles") {
            VStack(alignment: .leading, spacing: 8) {
                Text("Boyboy • Local Ollama")
                    .font(.headline)
                Text(appState.connectionStatus.isConnected ? "Connected (\(appState.installedModels.count) models)" : "Ollama Offline")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Divider()
                Button("Quick Ask (⌥Space)") {
                    quickLauncher.toggle()
                }
                Button("New Conversation") {
                    appState.createConversation(context: modelContainer.mainContext)
                    NSApplication.shared.activate(ignoringOtherApps: true)
                }
                Button("Open Boyboy") {
                    NSApplication.shared.activate(ignoringOtherApps: true)
                }
                Divider()
                Button("Quit Boyboy") {
                    NSApplication.shared.terminate(nil)
                }
            }
            .padding(8)
        }
    }
}

private struct RootContentView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.modelContext) private var modelContext

    @Query(sort: \Conversation.updatedAt, order: .reverse) private var conversations: [Conversation]

    private var selectedConversation: Conversation? {
        if let id = appState.selectedConversationID {
            return conversations.first(where: { $0.id == id })
        }
        return conversations.first
    }

    var body: some View {
        @Bindable var state = appState

        NavigationSplitView {
            SidebarView()
                .navigationSplitViewColumnWidth(min: 230, ideal: 260, max: 320)
        } detail: {
            ZStack(alignment: .top) {
                detailContent
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                if let errorText = appState.activeErrorBanner {
                    HStack(spacing: 10) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.yellow)
                        Text(errorText)
                            .font(.caption)
                            .lineLimit(2)
                        Spacer()
                        Button("Dismiss") {
                            appState.activeErrorBanner = nil
                        }
                        .font(.caption.weight(.semibold))
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 10))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10)
                            .stroke(Color.orange.opacity(0.4), lineWidth: 1)
                    )
                    .padding(16)
                    .frame(maxWidth: 520)
                }
            }
            .inspector(isPresented: $state.showInspector) {
                if let conv = selectedConversation, appState.selectedSection == .chat {
                    InspectorView(conversation: conv)
                        .inspectorColumnWidth(min: 290, ideal: 320, max: 420)
                } else {
                    ContentUnavailableView(
                        "Inspector",
                        systemImage: "sidebar.right",
                        description: Text("Select a conversation to inspect parameters and API logs.")
                    )
                    .inspectorColumnWidth(min: 290, ideal: 320, max: 420)
                }
            }
        }
        .onAppear {
            if appState.selectedConversationID == nil, let first = conversations.first {
                appState.selectedConversationID = first.id
            }
        }
    }

    @ViewBuilder
    private var detailContent: some View {
        switch appState.selectedSection {
        case .chat:
            if let conv = selectedConversation {
                ChatView(conversation: conv)
            } else {
                VStack(spacing: 16) {
                    if let logo = NSImage(named: "BoyboyLogo") {
                        Image(nsImage: logo)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 120, height: 120)
                            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                            .shadow(color: .black.opacity(0.12), radius: 10, y: 4)
                    } else {
                        Image(systemName: "sparkles")
                            .font(.system(size: 40))
                            .foregroundStyle(.secondary)
                    }
                    Text("Welcome to Boyboy")
                        .font(.title2.weight(.semibold))
                    Text("Your native macOS workspace, playground, and automation hub for Ollama.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Button {
                        appState.createConversation(context: modelContext)
                    } label: {
                        Label("Start New Conversation", systemImage: "plus")
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        case .knowledge:
            KnowledgeView()
        case .customizations:
            CustomizationsView()
        case .automations:
            AutomationsView()
        case .models:
            ModelsView()
        case .presets:
            PresetsView()
        case .settings:
            SettingsView()
        }
    }
}
