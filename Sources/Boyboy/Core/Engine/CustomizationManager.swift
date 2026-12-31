import Foundation

public enum CustomizationScope: String, Codable, Sendable, CaseIterable, Identifiable {
    case builtIn = "Built-in"
    case global = "Global"
    case project = "Project"

    public var id: String { rawValue }
}

public enum RuleActivation: String, Codable, Sendable, CaseIterable, Identifiable {
    case always = "always"
    case manual = "manual"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .always: return "Always On"
        case .manual: return "Manual (@name)"
        }
    }
}

public struct BoyboyRule: Identifiable, Sendable, Hashable {
    public var id: String { fileURL.path }
    public let name: String
    public let description: String
    public let activation: RuleActivation
    public let body: String
    public let scope: CustomizationScope
    public let fileURL: URL

    public init(
        name: String,
        description: String,
        activation: RuleActivation,
        body: String,
        scope: CustomizationScope,
        fileURL: URL
    ) {
        self.name = name
        self.description = description
        self.activation = activation
        self.body = body
        self.scope = scope
        self.fileURL = fileURL
    }
}

public struct BoyboySkill: Identifiable, Sendable, Hashable {
    public var id: String { fileURL.path }
    public let name: String
    public let description: String
    public let body: String
    public let scope: CustomizationScope
    public let fileURL: URL

    public init(
        name: String,
        description: String,
        body: String,
        scope: CustomizationScope,
        fileURL: URL
    ) {
        self.name = name
        self.description = description
        self.body = body
        self.scope = scope
        self.fileURL = fileURL
    }
}

public struct ParsedFrontmatter: Sendable, Equatable {
    public let metadata: [String: String]
    public let body: String
}

public enum CustomizationManager {
    public static var globalRootURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".boyboy", isDirectory: true)
    }

    public static var globalRulesURL: URL {
        globalRootURL.appendingPathComponent("rules", isDirectory: true)
    }

    public static var globalSkillsURL: URL {
        globalRootURL.appendingPathComponent("skills", isDirectory: true)
    }

    public static func projectRootURL(projectFolderPath: String) -> URL {
        URL(fileURLWithPath: projectFolderPath)
            .appendingPathComponent(".boyboy", isDirectory: true)
    }

    public static func ensureGlobalDirectoriesExist() {
        let fm = FileManager.default
        try? fm.createDirectory(at: globalRulesURL, withIntermediateDirectories: true)
        try? fm.createDirectory(at: globalSkillsURL, withIntermediateDirectories: true)
    }

    // MARK: - YAML Frontmatter Parser

    public static func parseFrontmatter(_ raw: String) -> ParsedFrontmatter {
        let normalized = raw.replacingOccurrences(of: "\r\n", with: "\n")
        let trimmedStart = normalized.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmedStart.hasPrefix("---\n") || trimmedStart.hasPrefix("---\r") else {
            return ParsedFrontmatter(metadata: [:], body: trimmedStart)
        }

        let lines = normalized.components(separatedBy: "\n")
        guard lines.first?.trimmingCharacters(in: .whitespaces) == "---" else {
            return ParsedFrontmatter(metadata: [:], body: trimmedStart)
        }

        var metadata: [String: String] = [:]
        var closingIndex: Int?

        for i in 1..<lines.count {
            let line = lines[i]
            if line.trimmingCharacters(in: .whitespaces) == "---" {
                closingIndex = i
                break
            }
            if let colonIdx = line.firstIndex(of: ":") {
                let key = String(line[..<colonIdx]).trimmingCharacters(in: .whitespaces).lowercased()
                var val = String(line[line.index(after: colonIdx)...]).trimmingCharacters(in: .whitespaces)
                if (val.hasPrefix("\"") && val.hasSuffix("\"")) || (val.hasPrefix("'") && val.hasSuffix("'")) {
                    val = String(val.dropFirst().dropLast())
                }
                if !key.isEmpty {
                    metadata[key] = val
                }
            }
        }

        guard let closingIndex else {
            return ParsedFrontmatter(metadata: [:], body: trimmedStart)
        }

        let bodyLines = lines[(closingIndex + 1)...]
        let body = bodyLines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        return ParsedFrontmatter(metadata: metadata, body: body)
    }

    // MARK: - Discovery (Project overrides Global by name)

    public static func loadRules(
        projectFolderPath: String? = nil,
        globalDirectory: URL? = nil
    ) -> [BoyboyRule] {
        let globalDir = globalDirectory ?? globalRulesURL
        var byName: [String: BoyboyRule] = [:]

        for rule in scanRulesDirectory(globalDir, scope: .global) {
            byName[rule.name.lowercased()] = rule
        }

        if let projectFolderPath, !projectFolderPath.isEmpty {
            let projectDir = projectRootURL(projectFolderPath: projectFolderPath)
                .appendingPathComponent("rules", isDirectory: true)
            for rule in scanRulesDirectory(projectDir, scope: .project) {
                byName[rule.name.lowercased()] = rule
            }
        }

        return byName.values.sorted {
            if $0.scope != $1.scope { return $0.scope == .project }
            return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }

    public static func loadSkills(
        projectFolderPath: String? = nil,
        globalDirectory: URL? = nil,
        includeBuiltIn: Bool = true
    ) -> [BoyboySkill] {
        let globalDir = globalDirectory ?? globalSkillsURL
        var byName: [String: BoyboySkill] = [:]

        // Precedence: Built-in < Global < Project
        if includeBuiltIn {
            for skill in BuiltInSkills.all {
                byName[skill.name.lowercased()] = skill
            }
        }

        for skill in scanSkillsDirectory(globalDir, scope: .global) {
            byName[skill.name.lowercased()] = skill
        }

        if let projectFolderPath, !projectFolderPath.isEmpty {
            let projectDir = projectRootURL(projectFolderPath: projectFolderPath)
                .appendingPathComponent("skills", isDirectory: true)
            for skill in scanSkillsDirectory(projectDir, scope: .project) {
                byName[skill.name.lowercased()] = skill
            }
        }

        let scopeRank: (CustomizationScope) -> Int = { scope in
            switch scope {
            case .project: return 0
            case .global: return 1
            case .builtIn: return 2
            }
        }

        return byName.values.sorted {
            if $0.scope != $1.scope { return scopeRank($0.scope) < scopeRank($1.scope) }
            return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }

    private static func scanRulesDirectory(_ dirURL: URL, scope: CustomizationScope) -> [BoyboyRule] {
        let fm = FileManager.default
        guard let items = try? fm.contentsOfDirectory(
            at: dirURL,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        var results: [BoyboyRule] = []
        for url in items where url.pathExtension.lowercased() == "md" {
            guard let raw = try? String(contentsOf: url, encoding: .utf8) else { continue }
            let parsed = parseFrontmatter(raw)
            let fallbackName = url.deletingPathExtension().lastPathComponent
            let name = parsed.metadata["name"].flatMap { $0.isEmpty ? nil : $0 } ?? fallbackName
            let description = parsed.metadata["description"] ?? ""
            let activationRaw = parsed.metadata["activation"]?.lowercased() ?? "always"
            let activation = RuleActivation(rawValue: activationRaw) ?? .always

            results.append(BoyboyRule(
                name: name,
                description: description,
                activation: activation,
                body: parsed.body,
                scope: scope,
                fileURL: url
            ))
        }
        return results
    }

    private static func scanSkillsDirectory(_ dirURL: URL, scope: CustomizationScope) -> [BoyboySkill] {
        let fm = FileManager.default
        guard let items = try? fm.contentsOfDirectory(
            at: dirURL,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        var results: [BoyboySkill] = []
        for item in items {
            let isDir = (try? item.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            let skillFile: URL
            if isDir {
                skillFile = item.appendingPathComponent("SKILL.md")
            } else if item.pathExtension.lowercased() == "md" {
                skillFile = item
            } else {
                continue
            }

            guard fm.fileExists(atPath: skillFile.path),
                  let raw = try? String(contentsOf: skillFile, encoding: .utf8) else {
                continue
            }

            let parsed = parseFrontmatter(raw)
            let fallbackName = isDir ? item.lastPathComponent : item.deletingPathExtension().lastPathComponent
            let name = parsed.metadata["name"].flatMap { $0.isEmpty ? nil : $0 } ?? fallbackName
            let description = parsed.metadata["description"] ?? "Custom skill instructions."

            results.append(BoyboySkill(
                name: name,
                description: description,
                body: parsed.body,
                scope: scope,
                fileURL: skillFile
            ))
        }
        return results
    }

    // MARK: - Save & Delete

    @discardableResult
    public static func saveRule(
        name: String,
        description: String,
        activation: RuleActivation,
        body: String,
        scope: CustomizationScope,
        projectFolderPath: String?,
        existingURL: URL? = nil
    ) throws -> URL {
        let slug = sanitizeSlug(name)
        let targetURL: URL
        if let existingURL {
            targetURL = existingURL
        } else {
            let baseDir: URL
            if scope == .project, let projectFolderPath, !projectFolderPath.isEmpty {
                baseDir = projectRootURL(projectFolderPath: projectFolderPath).appendingPathComponent("rules", isDirectory: true)
            } else {
                baseDir = globalRulesURL
            }
            try FileManager.default.createDirectory(at: baseDir, withIntermediateDirectories: true)
            targetURL = baseDir.appendingPathComponent("\(slug).md")
        }

        let markdown = """
        ---
        name: \(name.trimmingCharacters(in: .whitespacesAndNewlines))
        description: \(description.trimmingCharacters(in: .whitespacesAndNewlines))
        activation: \(activation.rawValue)
        ---

        \(body.trimmingCharacters(in: .whitespacesAndNewlines))
        """
        try markdown.write(to: targetURL, atomically: true, encoding: .utf8)
        return targetURL
    }

    @discardableResult
    public static func saveSkill(
        name: String,
        description: String,
        body: String,
        scope: CustomizationScope,
        projectFolderPath: String?,
        existingURL: URL? = nil
    ) throws -> URL {
        let slug = sanitizeSlug(name)
        let targetURL: URL
        if let existingURL {
            targetURL = existingURL
        } else {
            let baseDir: URL
            if scope == .project, let projectFolderPath, !projectFolderPath.isEmpty {
                baseDir = projectRootURL(projectFolderPath: projectFolderPath).appendingPathComponent("skills", isDirectory: true)
            } else {
                baseDir = globalSkillsURL
            }
            let skillFolder = baseDir.appendingPathComponent(slug, isDirectory: true)
            try FileManager.default.createDirectory(at: skillFolder, withIntermediateDirectories: true)
            targetURL = skillFolder.appendingPathComponent("SKILL.md")
        }

        let markdown = """
        ---
        name: \(name.trimmingCharacters(in: .whitespacesAndNewlines))
        description: \(description.trimmingCharacters(in: .whitespacesAndNewlines))
        ---

        \(body.trimmingCharacters(in: .whitespacesAndNewlines))
        """
        try markdown.write(to: targetURL, atomically: true, encoding: .utf8)
        return targetURL
    }

    public static func deleteItem(at fileURL: URL) throws {
        let fm = FileManager.default
        if fileURL.lastPathComponent == "SKILL.md" {
            try fm.removeItem(at: fileURL.deletingLastPathComponent())
        } else {
            try fm.removeItem(at: fileURL)
        }
    }

    public static func sanitizeSlug(_ raw: String) -> String {
        let lowered = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let allowed = lowered.map { ch -> Character in
            if ch.isLetter || ch.isNumber || ch == "-" || ch == "_" {
                return ch
            }
            return "-"
        }
        let collapsed = String(allowed)
            .replacingOccurrences(of: "-+", with: "-", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        return collapsed.isEmpty ? "custom-\(Int(Date().timeIntervalSince1970))" : collapsed
    }

    // MARK: - Prompt Composition

    public static func buildCustomizationPrompt(
        rules: [BoyboyRule],
        skills: [BoyboySkill],
        disabledIDs: Set<String>,
        userMessage: String
    ) -> String {
        let activeRules = rules.filter { !disabledIDs.contains($0.id) }
        let activeSkills = skills.filter { !disabledIDs.contains($0.id) }

        var sections: [String] = []

        // 1. Always-on rules + manually @mentioned rules
        let lowerMsg = userMessage.lowercased()
        let triggeredRules = activeRules.filter { rule in
            if rule.activation == .always { return true }
            return lowerMsg.contains("@\(rule.name.lowercased())")
        }

        if !triggeredRules.isEmpty {
            var ruleLines = ["<rules>\nFollow these user-defined rules strictly:"]
            for rule in triggeredRules {
                ruleLines.append("\n### Rule: \(rule.name) (\(rule.scope.rawValue))\n\(rule.body)")
            }
            ruleLines.append("</rules>")
            sections.append(ruleLines.joined(separator: "\n"))
        }

        // 2. Directly invoked skills via /skill-name
        let invokedSkills = activeSkills.filter { skill in
            let slug = sanitizeSlug(skill.name)
            return lowerMsg.contains("/\(skill.name.lowercased())") || lowerMsg.contains("/\(slug)")
        }

        if !invokedSkills.isEmpty {
            var invokedLines = ["<active_skills>\nThe user explicitly invoked the following skill(s). Follow their instructions completely:"]
            for skill in invokedSkills {
                invokedLines.append("\n### Skill: \(skill.name)\n\(skill.body)")
            }
            invokedLines.append("</active_skills>")
            sections.append(invokedLines.joined(separator: "\n"))
        }

        // 3. Progressive disclosure index of all remaining active skills
        let remainingSkills = activeSkills.filter { skill in
            !invokedSkills.contains(where: { $0.id == skill.id })
        }

        if !remainingSkills.isEmpty {
            var indexLines = [
                "<available_skills>",
                "If a skill below matches the user's task, call `read_skill(name: \"<skill-name>\")` to load its full instructions before proceeding:"
            ]
            for skill in remainingSkills {
                indexLines.append("- \(skill.name): \(skill.description)")
            }
            indexLines.append("</available_skills>")
            sections.append(indexLines.joined(separator: "\n"))
        }

        return sections.joined(separator: "\n\n")
    }
}
