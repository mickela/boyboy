import SwiftData
import SwiftUI

public struct PresetsView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \PromptPreset.createdAt) private var presets: [PromptPreset]

    @State private var showCreate = false
    @State private var name = ""
    @State private var systemPrompt = ""
    @State private var temperature: Double = 0.7
    @State private var jsonMode = false

    public init() {}

    public var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Prompt Presets")
                        .font(.title2.weight(.semibold))
                    Text("Reusable system prompts and parameter profiles for the Developer Playground.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    showCreate = true
                } label: {
                    Label("New Preset", systemImage: "plus")
                }
                .buttonStyle(.borderedProminent)
            }
            .padding(20)

            Divider().opacity(0.4)

            ScrollView {
                LazyVStack(spacing: 12) {
                    ForEach(presets) { preset in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text(preset.name)
                                    .font(.headline)
                                Spacer()
                                Text("Temp \(String(format: "%.2f", preset.temperature)) • ctx \(preset.numCtx)")
                                    .font(.caption.monospaced())
                                    .foregroundStyle(.secondary)
                                if preset.jsonMode {
                                    Text("JSON")
                                        .font(.caption2.bold())
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(Color.orange.opacity(0.2), in: Capsule())
                                        .foregroundStyle(.orange)
                                }
                                Button(role: .destructive) {
                                    modelContext.delete(preset)
                                    try? modelContext.save()
                                } label: {
                                    Image(systemName: "trash")
                                }
                                .buttonStyle(.borderless)
                            }
                            Text(preset.systemPrompt)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        .padding(14)
                        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 12))
                    }
                }
                .padding(20)
            }
        }
        .sheet(isPresented: $showCreate) {
            VStack(alignment: .leading, spacing: 14) {
                Text("New Prompt Preset")
                    .font(.title3.weight(.semibold))
                Form {
                    TextField("Preset Name", text: $name)
                    HStack {
                        Text("Temperature: \(String(format: "%.2f", temperature))")
                        Slider(value: $temperature, in: 0...2, step: 0.05)
                    }
                    Toggle("JSON Mode", isOn: $jsonMode)
                    Section("System Prompt") {
                        TextEditor(text: $systemPrompt)
                            .frame(minHeight: 100)
                    }
                }
                .formStyle(.grouped)
                HStack {
                    Spacer()
                    Button("Cancel") { showCreate = false }
                    Button("Save") {
                        let preset = PromptPreset(
                            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
                            systemPrompt: systemPrompt,
                            parameters: GenerationParameters(temperature: temperature, jsonMode: jsonMode)
                        )
                        modelContext.insert(preset)
                        try? modelContext.save()
                        name = ""
                        systemPrompt = ""
                        showCreate = false
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .padding(20)
            .frame(width: 440, height: 420)
        }
    }
}
