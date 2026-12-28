import SwiftUI

public struct CompareView: View {
    @Environment(AppState.self) private var appState

    @State private var modelA: String
    @State private var modelB: String
    @State private var systemPrompt: String = ""
    @State private var prompt: String = ""

    @State private var outputA: String = ""
    @State private var outputB: String = ""
    @State private var metricsA: String = ""
    @State private var metricsB: String = ""
    @State private var isRunningA = false
    @State private var isRunningB = false
    @State private var runTask: Task<Void, Never>?

    public init(initialModelA: String) {
        _modelA = State(initialValue: initialModelA)
        _modelB = State(initialValue: "")
    }

    public var body: some View {
        VStack(spacing: 0) {
            // Controls bar
            HStack(spacing: 12) {
                Label("Compare Playground", systemImage: "rectangle.split.2x1")
                    .font(.headline)
                Spacer()
                if isRunningA || isRunningB {
                    Button("Stop Both", role: .destructive) {
                        runTask?.cancel()
                        isRunningA = false
                        isRunningB = false
                    }
                    .buttonStyle(.bordered)
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)

            Divider().opacity(0.4)

            // Side-by-side panes
            HSplitView {
                comparePane(
                    label: "Model A",
                    selectedModel: $modelA,
                    output: outputA,
                    metrics: metricsA,
                    isRunning: isRunningA
                )
                comparePane(
                    label: "Model B",
                    selectedModel: $modelB,
                    output: outputB,
                    metrics: metricsB,
                    isRunning: isRunningB
                )
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Divider().opacity(0.4)

            // Shared prompt bar
            VStack(spacing: 8) {
                TextField("Optional shared system prompt...", text: $systemPrompt)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))

                HStack(spacing: 10) {
                    TextField("Enter a prompt to test both models simultaneously...", text: $prompt, axis: .vertical)
                        .textFieldStyle(.plain)
                        .font(.system(size: 14))
                        .lineLimit(1...5)
                        .onSubmit { runComparison() }

                    Button(action: runComparison) {
                        Label("Run Both", systemImage: "play.fill")
                            .font(.system(size: 12, weight: .semibold))
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || modelA.isEmpty || modelB.isEmpty)
                }
                .padding(12)
                .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 14))
            }
            .padding(16)
        }
        .onAppear {
            if modelA.isEmpty {
                modelA = appState.installedModels.first?.name ?? ""
            }
            if modelB.isEmpty {
                modelB = appState.installedModels.dropFirst().first?.name ?? modelA
            }
        }
    }

    private func comparePane(
        label: String,
        selectedModel: Binding<String>,
        output: String,
        metrics: String,
        isRunning: Bool
    ) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Picker(label, selection: selectedModel) {
                    ForEach(appState.installedModels) { model in
                        Text(model.name).tag(model.name)
                    }
                }
                .pickerStyle(.menu)
                .labelsHidden()

                Spacer()

                if isRunning {
                    ProgressView().controlSize(.small)
                } else if !metrics.isEmpty {
                    Text(metrics)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(Color.primary.opacity(0.03))

            Divider().opacity(0.3)

            ScrollView {
                if output.isEmpty && !isRunning {
                    Text("Output will appear here...")
                        .foregroundStyle(.tertiary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(16)
                } else {
                    MarkdownRendererView(content: output)
                        .padding(16)
                }
            }
        }
        .frame(minWidth: 260)
    }

    private func runComparison() {
        let trimmed = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !modelA.isEmpty, !modelB.isEmpty else { return }

        runTask?.cancel()
        outputA = ""
        outputB = ""
        metricsA = ""
        metricsB = ""
        isRunningA = true
        isRunningB = true

        var builtPayloads: [OllamaChatMessagePayload] = []
        let sys = systemPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        if !sys.isEmpty {
            builtPayloads.append(OllamaChatMessagePayload(role: "system", content: sys))
        }
        builtPayloads.append(OllamaChatMessagePayload(role: "user", content: trimmed))

        let payloads = builtPayloads
        let client = appState.ollamaClient
        let mA = modelA
        let mB = modelB

        runTask = Task {
            await withTaskGroup(of: Void.self) { group in
                group.addTask { [payloads, client, mA] in
                    do {
                        let stream = await client.streamChat(model: mA, messages: payloads, parameters: .default)
                        for try await event in stream {
                            await MainActor.run {
                                switch event {
                                case .token(let chunk):
                                    outputA += chunk
                                case .completed(let m, _):
                                    if let tps = m.tokensPerSecond {
                                        metricsA = String(format: "%.1f tok/s • %dms", tps, m.durationMs)
                                    }
                                default:
                                    break
                                }
                            }
                        }
                    } catch {
                        await MainActor.run {
                            outputA = "Error: \(error.localizedDescription)"
                        }
                    }
                    await MainActor.run { isRunningA = false }
                }

                group.addTask { [payloads, client, mB] in
                    do {
                        let stream = await client.streamChat(model: mB, messages: payloads, parameters: .default)
                        for try await event in stream {
                            await MainActor.run {
                                switch event {
                                case .token(let chunk):
                                    outputB += chunk
                                case .completed(let m, _):
                                    if let tps = m.tokensPerSecond {
                                        metricsB = String(format: "%.1f tok/s • %dms", tps, m.durationMs)
                                    }
                                default:
                                    break
                                }
                            }
                        }
                    } catch {
                        await MainActor.run {
                            outputB = "Error: \(error.localizedDescription)"
                        }
                    }
                    await MainActor.run { isRunningB = false }
                }
            }
        }
    }
}
