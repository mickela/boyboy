import AppKit
import SwiftData
import SwiftUI

public struct SettingsView: View {
    @Environment(AppState.self) private var appState
    @Query private var projects: [Project]
    @Query private var conversations: [Conversation]
    @Query private var messages: [Message]

    public init() {}

    public var body: some View {
        @Bindable var state = appState

        VStack(spacing: 0) {
            HStack {
                Text("Settings")
                    .font(.title2.weight(.semibold))
                Spacer()
            }
            .padding(20)

            Divider().opacity(0.4)

            Form {
                Section("Ollama Server") {
                    TextField("Base URL", text: $state.ollamaBaseURL)
                        .textFieldStyle(.roundedBorder)

                    HStack {
                        connectionBadge
                        Spacer()
                        Button("Test Connection") {
                            Task { await appState.refreshOllama() }
                        }
                        .buttonStyle(.bordered)
                    }

                    Picker("Default Model", selection: $state.defaultModel) {
                        Text("None").tag("")
                        ForEach(appState.installedModels) { model in
                            Text(model.name).tag(model.name)
                        }
                    }
                }

                Section("Appearance & Typography") {
                    Picker("Theme", selection: $state.appearance) {
                        ForEach(AppAppearance.allCases) { mode in
                            Text(mode.rawValue).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)

                    Picker("Chat Font", selection: $state.chatFontFamily) {
                        ForEach(ChatFontFamily.allCases) { family in
                            Text(family.rawValue).tag(family)
                        }
                    }

                    HStack {
                        Text("Font Size (\(String(format: "%.1f", state.chatFontSize)) pt)")
                        Spacer()
                        Slider(value: $state.chatFontSize, in: 12.5...18.0, step: 0.5)
                            .frame(width: 180)
                    }

                    HStack {
                        Text("Line Spacing (\(String(format: "%.1f", state.chatLineSpacing)) pt)")
                        Spacer()
                        Slider(value: $state.chatLineSpacing, in: 4.0...12.0, step: 0.5)
                            .frame(width: 180)
                    }
                }

                Section("Global Quick Launcher") {
                    Toggle("Enable ⌥Space Floating Quick Launcher", isOn: $state.quickLauncherEnabled)
                    Text("Press Option + Space from any app to open a floating Ollama quick-ask panel.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Section("Desktop Notifications & Sounds") {
                    Toggle("Enable Desktop Notifications", isOn: $state.notificationsEnabled)

                    if state.notificationsEnabled {
                        Toggle("Only notify when Boyboy is in background", isOn: $state.notifyOnlyWhenInBackground)
                        Toggle("When permission is required (e.g. shell commands)", isOn: $state.notifyOnPermissionNeeded)
                        Toggle("When a message is answered", isOn: $state.notifyOnMessageAnswered)
                        Toggle("When a task, download, or automation finishes", isOn: $state.notifyOnTaskCompleted)

                        HStack(spacing: 10) {
                            Picker("Notification Sound", selection: $state.notificationSound) {
                                ForEach(NotificationSoundOption.allCases) { option in
                                    Text(option.rawValue).tag(option)
                                }
                            }

                            Button {
                                state.notificationSound.preview()
                            } label: {
                                Label("Preview", systemImage: "speaker.wave.2")
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }

                        Button("Send Test Notification") {
                            NotificationService.shared.notify(
                                kind: .taskCompleted,
                                title: "Boyboy Test Notification",
                                body: "Sound: \(state.notificationSound.rawValue) — Desktop notifications are working!",
                                preferences: state.notificationPreferences,
                                forceForeground: true
                            )
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }

                Section("Local SQLite Database") {
                    LabeledContent("File Path") {
                        Text(DatabaseStore.databaseURL.path)
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                    LabeledContent("Stored Records") {
                        Text("\(projects.count) projects • \(conversations.count) conversations • \(messages.count) messages")
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                    }
                    Button("Reveal boyboy.sqlite in Finder") {
                        NSWorkspace.shared.activateFileViewerSelecting([DatabaseStore.databaseURL])
                    }
                }
            }
            .formStyle(.grouped)
        }
    }

    @ViewBuilder
    private var connectionBadge: some View {
        switch appState.connectionStatus {
        case .connected(let version):
            Label("Connected to Ollama v\(version)", systemImage: "checkmark.circle.fill")
                .foregroundStyle(.green)
                .font(.subheadline)
        case .checking:
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text("Checking connection...").font(.subheadline)
            }
        case .disconnected(let reason):
            Label(reason, systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
                .font(.caption)
                .lineLimit(2)
        case .unknown:
            Label("Not checked yet", systemImage: "circle")
                .foregroundStyle(.secondary)
                .font(.subheadline)
        }
    }
}
