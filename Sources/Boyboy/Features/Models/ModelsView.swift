import SwiftUI

public struct ModelsView: View {
    @Environment(AppState.self) private var appState
    @State private var pullModelInput = ""

    public init() {}

    public var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Ollama Models")
                        .font(.title2.weight(.semibold))
                    Text("Manage locally installed models, pull new ones, and monitor loaded VRAM.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    Task { await appState.refreshOllama() }
                } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }
                .buttonStyle(.bordered)
            }
            .padding(20)

            Divider().opacity(0.4)

            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    // Pull a new model
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Pull Model from Ollama Library")
                            .font(.headline)

                        HStack(spacing: 10) {
                            TextField("e.g. llama3.2, qwen2.5-coder:7b, deepseek-r1:8b", text: $pullModelInput)
                                .textFieldStyle(.roundedBorder)
                                .onSubmit {
                                    appState.pullModel(name: pullModelInput)
                                }

                            if appState.pullingModelName != nil {
                                Button("Cancel", role: .destructive) {
                                    appState.cancelPull()
                                }
                                .buttonStyle(.bordered)
                            } else {
                                Button("Pull") {
                                    appState.pullModel(name: pullModelInput)
                                    pullModelInput = ""
                                }
                                .buttonStyle(.borderedProminent)
                                .disabled(pullModelInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                            }
                        }

                        if let pulling = appState.pullingModelName {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text("Pulling \(pulling)...")
                                        .font(.caption.weight(.medium))
                                    Spacer()
                                    Text(appState.pullStatusText)
                                        .font(.caption.monospaced())
                                        .foregroundStyle(.secondary)
                                }
                                if let progress = appState.pullProgress {
                                    ProgressView(value: progress)
                                } else {
                                    ProgressView()
                                        .progressViewStyle(.linear)
                                }
                            }
                            .padding(10)
                            .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
                        }
                    }

                    // Currently loaded in memory (/api/ps)
                    if !appState.runningModels.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Label("Loaded in Memory", systemImage: "memorychip")
                                .font(.headline)

                            ForEach(appState.runningModels) { running in
                                HStack {
                                    Circle()
                                        .fill(.green)
                                        .frame(width: 8, height: 8)
                                    Text(running.name)
                                        .font(.subheadline.weight(.medium))
                                    Spacer()
                                    Text("VRAM: \(running.formattedVRAM)")
                                        .font(.caption.monospaced())
                                        .foregroundStyle(.secondary)
                                    Text("Size: \(running.formattedSize)")
                                        .font(.caption.monospaced())
                                        .foregroundStyle(.secondary)
                                }
                                .padding(12)
                                .background(Color.green.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
                            }
                        }
                    }

                    // Installed models (/api/tags)
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Installed Models (\(appState.installedModels.count))")
                            .font(.headline)

                        if appState.installedModels.isEmpty {
                            Text("No local models found. Make sure Ollama is running or pull a model above.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .padding(.vertical, 12)
                        } else {
                            ForEach(appState.installedModels) { model in
                                HStack(spacing: 12) {
                                    Image(systemName: "cpu")
                                        .font(.title3)
                                        .foregroundStyle(Color.accentColor)
                                        .frame(width: 28)

                                    VStack(alignment: .leading, spacing: 3) {
                                        HStack(spacing: 8) {
                                            Text(model.name)
                                                .font(.subheadline.weight(.semibold))
                                            if appState.defaultModel == model.name {
                                                Text("Default")
                                                    .font(.caption2.weight(.semibold))
                                                    .padding(.horizontal, 6)
                                                    .padding(.vertical, 2)
                                                    .background(Color.accentColor.opacity(0.2), in: Capsule())
                                                    .foregroundStyle(Color.accentColor)
                                            }
                                        }
                                        HStack(spacing: 10) {
                                            Text(model.formattedSize)
                                            if let param = model.details?.parameterSize {
                                                Text("• \(param)")
                                            }
                                            if let quant = model.details?.quantizationLevel {
                                                Text("• \(quant)")
                                            }
                                            if let family = model.details?.family {
                                                Text("• \(family)")
                                            }
                                        }
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    }

                                    Spacer()

                                    if appState.defaultModel != model.name {
                                        Button("Set Default") {
                                            appState.defaultModel = model.name
                                        }
                                        .buttonStyle(.bordered)
                                        .controlSize(.small)
                                    }

                                    Button(role: .destructive) {
                                        Task { await appState.deleteModel(name: model.name) }
                                    } label: {
                                        Image(systemName: "trash")
                                    }
                                    .buttonStyle(.borderless)
                                    .help("Delete model from Ollama")
                                }
                                .padding(12)
                                .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 10))
                            }
                        }
                    }
                }
                .padding(20)
            }
        }
    }
}
