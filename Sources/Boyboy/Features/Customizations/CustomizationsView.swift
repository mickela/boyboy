import AppKit
import SwiftData
import SwiftUI

public struct CustomizationsView: View {
    @Environment(AppState.self) private var appState
    @Query(sort: \Project.createdAt) private var projects: [Project]

    @State private var selectedTab: CustomizationTab = .skills
    @State private var selectedProjectID: UUID?
    @State private var rules: [BoyboyRule] = []
    @State private var skills: [BoyboySkill] = []

    @State private var showSkillEditor = false
    @State private var editingSkill: BoyboySkill?
    @State private var previewingBuiltInSkill: BoyboySkill?
    @State private var showRuleEditor = false
    @State private var editingRule: BoyboyRule?

    public enum CustomizationTab: String, CaseIterable, Identifiable {
        case skills = "Skills"
        case rules = "Rules"

        public var id: String { rawValue }
    }

    public init() {}

    private var selectedProject: Project? {
        if let id = selectedProjectID {
            return projects.first(where: { $0.id == id })
        }
        return projects.first
    }

    private var linkedFolderPath: String? {
        selectedProject?.folderPath
    }

    public var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Skills & Rules")
                        .font(.title2.weight(.semibold))
                    Text("File-backed in ~/.boyboy/ (Global) and <project>/.boyboy/ (Project overrides Global).")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                if !projects.isEmpty {
                    Picker("Project", selection: Binding(
                        get: { selectedProject?.id ?? projects.first?.id },
                        set: {
                            selectedProjectID = $0
                            reload()
                        }
                    )) {
                        ForEach(projects) { project in
                            Text(project.name).tag(Optional(project.id))
                        }
                    }
                    .frame(width: 150)
                }

                Button {
                    CustomizationManager.ensureGlobalDirectoriesExist()
                    NSWorkspace.shared.open(CustomizationManager.globalRootURL)
                } label: {
                    Label("Open ~/.boyboy", systemImage: "folder")
                }
                .buttonStyle(.bordered)

                Button {
                    reload()
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.bordered)
                .help("Reload from disk")

                Button {
                    if selectedTab == .skills {
                        editingSkill = nil
                        showSkillEditor = true
                    } else {
                        editingRule = nil
                        showRuleEditor = true
                    }
                } label: {
                    Label(selectedTab == .skills ? "New Skill" : "New Rule", systemImage: "plus")
                }
                .buttonStyle(.borderedProminent)
            }
            .padding(20)

            HStack {
                Picker("Section", selection: $selectedTab) {
                    ForEach(CustomizationTab.allCases) { tab in
                        Text("\(tab.rawValue) (\(tab == .skills ? skills.count : rules.count))")
                            .tag(tab)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 260)

                Spacer()

                if selectedTab == .skills {
                    Text("Invoke in chat via /skill-name or let the model call read_skill automatically.")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                } else {
                    Text("Always-On rules apply to every turn. Manual rules trigger via @rule-name.")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 12)

            Divider().opacity(0.4)

            if selectedTab == .skills {
                skillsList
            } else {
                rulesList
            }
        }
        .onAppear {
            if selectedProjectID == nil {
                selectedProjectID = projects.first?.id
            }
            reload()
        }
        .onChange(of: appState.customizationsVersion) { _, _ in
            reload()
        }
        .sheet(isPresented: $showSkillEditor) {
            SkillEditorSheet(
                existing: editingSkill,
                hasLinkedProject: linkedFolderPath != nil && !(linkedFolderPath?.isEmpty ?? true),
                projectFolderPath: linkedFolderPath
            ) {
                appState.notifyCustomizationsChanged()
                reload()
            }
        }
        .sheet(item: $previewingBuiltInSkill) { skill in
            BuiltInSkillPreviewSheet(skill: skill) {
                _ = try? CustomizationManager.saveSkill(
                    name: skill.name,
                    description: skill.description,
                    body: skill.body,
                    scope: .global,
                    projectFolderPath: nil
                )
                appState.notifyCustomizationsChanged()
                reload()
            }
        }
        .sheet(isPresented: $showRuleEditor) {
            RuleEditorSheet(
                existing: editingRule,
                hasLinkedProject: linkedFolderPath != nil && !(linkedFolderPath?.isEmpty ?? true),
                projectFolderPath: linkedFolderPath
            ) {
                appState.notifyCustomizationsChanged()
                reload()
            }
        }
    }

    // MARK: - Skills List

    private var skillsList: some View {
        Group {
            if skills.isEmpty {
                ContentUnavailableView(
                    "No Skills Yet",
                    systemImage: "wand.and.stars",
                    description: Text("Create a reusable SKILL.md instruction package—or drop one into ~/.boyboy/skills/<name>/SKILL.md.")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 12) {
                        ForEach(skills) { skill in
                            skillCard(skill)
                        }
                    }
                    .padding(20)
                }
            }
        }
    }

    private func skillCard(_ skill: BoyboySkill) -> some View {
        let isEnabled = Binding<Bool>(
            get: { appState.isCustomizationEnabled(skill.id) },
            set: { appState.setCustomizationEnabled(skill.id, enabled: $0) }
        )
        let slug = CustomizationManager.sanitizeSlug(skill.name)

        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Toggle("", isOn: isEnabled)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.small)

                Text(skill.name)
                    .font(.headline)

                Text("/\(slug)")
                    .font(.caption.monospaced())
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(Color.accentColor.opacity(0.15), in: Capsule())
                    .foregroundStyle(Color.accentColor)

                scopeBadge(skill.scope)

                Spacer()

                if skill.scope == .builtIn {
                    Button {
                        previewingBuiltInSkill = skill
                    } label: {
                        Label("Inspect", systemImage: "eye")
                            .font(.caption)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                } else {
                    Button {
                        editingSkill = skill
                        showSkillEditor = true
                    } label: {
                        Image(systemName: "pencil")
                    }
                    .buttonStyle(.borderless)
                    .help("Edit Skill")

                    Button {
                        NSWorkspace.shared.activateFileViewerSelecting([skill.fileURL])
                    } label: {
                        Image(systemName: "folder")
                    }
                    .buttonStyle(.borderless)
                    .help("Reveal SKILL.md in Finder")

                    Button(role: .destructive) {
                        try? CustomizationManager.deleteItem(at: skill.fileURL)
                        appState.notifyCustomizationsChanged()
                        reload()
                    } label: {
                        Image(systemName: "trash")
                    }
                    .buttonStyle(.borderless)
                }
            }

            if !skill.description.isEmpty {
                Text(skill.description)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            Text(skill.body)
                .font(.caption.monospaced())
                .foregroundStyle(.tertiary)
                .lineLimit(3)
        }
        .padding(14)
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(Color.primary.opacity(0.08), lineWidth: 1)
        )
    }

    // MARK: - Rules List

    private var rulesList: some View {
        Group {
            if rules.isEmpty {
                ContentUnavailableView(
                    "No Rules Yet",
                    systemImage: "checklist",
                    description: Text("Create persistent behavioral rules (Always On or Manual @name)—or add .md files to ~/.boyboy/rules/.")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 12) {
                        ForEach(rules) { rule in
                            ruleCard(rule)
                        }
                    }
                    .padding(20)
                }
            }
        }
    }

    private func ruleCard(_ rule: BoyboyRule) -> some View {
        let isEnabled = Binding<Bool>(
            get: { appState.isCustomizationEnabled(rule.id) },
            set: { appState.setCustomizationEnabled(rule.id, enabled: $0) }
        )

        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Toggle("", isOn: isEnabled)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.small)

                Text(rule.name)
                    .font(.headline)

                Text(rule.activation.displayName)
                    .font(.caption2.weight(.semibold))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(
                        (rule.activation == .always ? Color.green : Color.orange).opacity(0.16),
                        in: Capsule()
                    )
                    .foregroundStyle(rule.activation == .always ? .green : .orange)

                scopeBadge(rule.scope)

                Spacer()

                Button {
                    editingRule = rule
                    showRuleEditor = true
                } label: {
                    Image(systemName: "pencil")
                }
                .buttonStyle(.borderless)
                .help("Edit Rule")

                Button {
                    NSWorkspace.shared.activateFileViewerSelecting([rule.fileURL])
                } label: {
                    Image(systemName: "folder")
                }
                .buttonStyle(.borderless)
                .help("Reveal Rule in Finder")

                Button(role: .destructive) {
                    try? CustomizationManager.deleteItem(at: rule.fileURL)
                    appState.notifyCustomizationsChanged()
                    reload()
                } label: {
                    Image(systemName: "trash")
                }
                .buttonStyle(.borderless)
            }

            if !rule.description.isEmpty {
                Text(rule.description)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            Text(rule.body)
                .font(.caption.monospaced())
                .foregroundStyle(.tertiary)
                .lineLimit(3)
        }
        .padding(14)
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(Color.primary.opacity(0.08), lineWidth: 1)
        )
    }

    private func scopeBadge(_ scope: CustomizationScope) -> some View {
        let tint: Color = switch scope {
        case .builtIn: .teal
        case .project: .purple
        case .global: .secondary
        }
        return Text(scope.rawValue)
            .font(.caption2.weight(.medium))
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(tint.opacity(0.14), in: Capsule())
            .foregroundStyle(tint)
    }

    private func reload() {
        rules = CustomizationManager.loadRules(projectFolderPath: linkedFolderPath)
        skills = CustomizationManager.loadSkills(projectFolderPath: linkedFolderPath)
    }
}

// MARK: - Skill Editor Sheet

private struct SkillEditorSheet: View {
    @Environment(\.dismiss) private var dismiss

    let existing: BoyboySkill?
    let hasLinkedProject: Bool
    let projectFolderPath: String?
    let onSaved: () -> Void

    @State private var name: String = ""
    @State private var description: String = ""
    @State private var bodyText: String = ""
    @State private var scope: CustomizationScope = .global

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(existing == nil ? "New Skill (SKILL.md)" : "Edit Skill")
                .font(.title3.weight(.semibold))

            Form {
                TextField("Skill Name", text: $name, prompt: Text("e.g. swift-reviewer"))
                TextField("Description (when should the model use this?)", text: $description, prompt: Text("Reviews Swift code for concurrency & clarity"))

                if existing == nil {
                    Picker("Scope", selection: $scope) {
                        Text("Global (~/.boyboy/skills)").tag(CustomizationScope.global)
                        if hasLinkedProject {
                            Text("Project (.boyboy/skills)").tag(CustomizationScope.project)
                        }
                    }
                }

                Section("Markdown Instructions") {
                    TextEditor(text: $bodyText)
                        .font(.system(size: 13, design: .monospaced))
                        .frame(minHeight: 200)
                }
            }
            .formStyle(.grouped)

            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Save Skill") {
                    _ = try? CustomizationManager.saveSkill(
                        name: name,
                        description: description,
                        body: bodyText,
                        scope: existing?.scope ?? scope,
                        projectFolderPath: projectFolderPath,
                        existingURL: existing?.fileURL
                    )
                    onSaved()
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || bodyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 540, height: 500)
        .onAppear {
            if let existing {
                name = existing.name
                description = existing.description
                bodyText = existing.body
                scope = existing.scope
            }
        }
    }
}

// MARK: - Rule Editor Sheet

private struct RuleEditorSheet: View {
    @Environment(\.dismiss) private var dismiss

    let existing: BoyboyRule?
    let hasLinkedProject: Bool
    let projectFolderPath: String?
    let onSaved: () -> Void

    @State private var name: String = ""
    @State private var description: String = ""
    @State private var activation: RuleActivation = .always
    @State private var bodyText: String = ""
    @State private var scope: CustomizationScope = .global

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(existing == nil ? "New Rule (.md)" : "Edit Rule")
                .font(.title3.weight(.semibold))

            Form {
                TextField("Rule Name", text: $name, prompt: Text("e.g. concise-answers"))
                TextField("Short Description", text: $description, prompt: Text("Keep replies direct and avoid filler"))

                Picker("Activation", selection: $activation) {
                    ForEach(RuleActivation.allCases) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }

                if existing == nil {
                    Picker("Scope", selection: $scope) {
                        Text("Global (~/.boyboy/rules)").tag(CustomizationScope.global)
                        if hasLinkedProject {
                            Text("Project (.boyboy/rules)").tag(CustomizationScope.project)
                        }
                    }
                }

                Section("Rule Instructions (Markdown)") {
                    TextEditor(text: $bodyText)
                        .font(.system(size: 13, design: .monospaced))
                        .frame(minHeight: 180)
                }
            }
            .formStyle(.grouped)

            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Save Rule") {
                    _ = try? CustomizationManager.saveRule(
                        name: name,
                        description: description,
                        activation: activation,
                        body: bodyText,
                        scope: existing?.scope ?? scope,
                        projectFolderPath: projectFolderPath,
                        existingURL: existing?.fileURL
                    )
                    onSaved()
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || bodyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 540, height: 520)
        .onAppear {
            if let existing {
                name = existing.name
                description = existing.description
                activation = existing.activation
                bodyText = existing.body
                scope = existing.scope
            }
        }
    }
}

// MARK: - Built-in Skill Preview Sheet

private struct BuiltInSkillPreviewSheet: View {
    @Environment(\.dismiss) private var dismiss

    let skill: BoyboySkill
    let onDuplicateToGlobal: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(skill.name)
                        .font(.title3.weight(.semibold))
                    Text("Built-in Skill • Invoke with /\(CustomizationManager.sanitizeSlug(skill.name))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }

            Text(skill.description)
                .font(.subheadline)
                .foregroundStyle(.secondary)

            ScrollView {
                Text(skill.body)
                    .font(.system(size: 12.5, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
            }
            .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 10))

            HStack {
                Button("Customize Copy in ~/.boyboy") {
                    onDuplicateToGlobal()
                    dismiss()
                }
                .buttonStyle(.bordered)

                Spacer()

                Button("Done") { dismiss() }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 580, height: 520)
    }
}
