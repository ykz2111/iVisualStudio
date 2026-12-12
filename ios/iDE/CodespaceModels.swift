import Foundation

/// Normalized lifecycle state for a GitHub Codespace, pairing color semantics
/// with explicit SF Symbols and VoiceOver announcements so status is never
/// communicated by color alone.
enum CodespaceLifecycleState: Equatable, Hashable, Sendable {
    case available
    case starting
    case rebuilding
    case queued
    case provisioning
    case updating
    case awaiting
    case exporting
    case shuttingDown
    case shutdown
    case archived
    case failed
    case unavailable
    case deleted
    case unknown(String)

    init(rawState: String) {
        let normalized = rawState
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: "_", with: "")
            .replacingOccurrences(of: "-", with: "")

        switch normalized {
        case "available": self = .available
        case "starting": self = .starting
        case "rebuilding": self = .rebuilding
        case "queued": self = .queued
        case "provisioning": self = .provisioning
        case "updating": self = .updating
        case "awaiting": self = .awaiting
        case "exporting": self = .exporting
        case "shuttingdown": self = .shuttingDown
        case "shutdown": self = .shutdown
        case "archived": self = .archived
        case "failed": self = .failed
        case "unavailable": self = .unavailable
        case "deleted": self = .deleted
        default: self = .unknown(rawState.trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }

    var isRunning: Bool {
        self == .available
    }

    var isBooting: Bool {
        switch self {
        case .starting, .rebuilding, .queued, .provisioning, .updating, .awaiting, .exporting:
            return true
        default:
            return false
        }
    }

    var isTransitioning: Bool {
        isBooting || self == .shuttingDown
    }

    var isStopped: Bool {
        switch self {
        case .shutdown, .archived:
            return true
        default:
            return false
        }
    }

    var isFailed: Bool {
        switch self {
        case .failed, .unavailable, .deleted:
            return true
        default:
            return false
        }
    }

    var displayLabel: String {
        switch self {
        case .available: return "Running"
        case .starting: return "Starting"
        case .rebuilding: return "Rebuilding"
        case .queued: return "Queued"
        case .provisioning: return "Provisioning"
        case .updating: return "Updating"
        case .awaiting: return "Awaiting"
        case .exporting: return "Exporting"
        case .shuttingDown: return "Stopping"
        case .shutdown: return "Stopped"
        case .archived: return "Archived"
        case .failed: return "Failed"
        case .unavailable: return "Unavailable"
        case .deleted: return "Deleted"
        case .unknown(let value): return value.isEmpty ? "Unknown" : value
        }
    }

    var symbolName: String {
        switch self {
        case .available: return "checkmark.circle.fill"
        case .starting, .rebuilding, .queued, .provisioning, .updating, .awaiting, .exporting, .shuttingDown:
            return "arrow.triangle.2.circlepath"
        case .shutdown: return "pause.circle.fill"
        case .archived: return "archivebox.fill"
        case .failed, .unavailable, .deleted: return "exclamationmark.triangle.fill"
        case .unknown: return "questionmark.circle"
        }
    }

    var announcement: String {
        switch self {
        case .available: return "Codespace running"
        case .starting, .rebuilding, .queued, .provisioning, .updating: return "Codespace starting"
        case .shuttingDown: return "Codespace stopping"
        case .shutdown, .archived: return "Codespace stopped"
        case .failed, .unavailable, .deleted: return "Codespace offline"
        case .awaiting, .exporting, .unknown: return "Codespace status \(displayLabel)"
        }
    }
}

/// Safe builder and parser for GitHub Codespaces forwarded port URLs
/// (`https://<codespace-name>-<port>.app.github.dev`).
enum CodespacePortURLBuilder {
    static let quickPorts = [3000, 5173, 8080, 8000]

    static func parsePort(_ raw: String) -> Int? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let port = Int(trimmed), (1...65_535).contains(port) else { return nil }
        return port
    }

    static func forwardedURL(codespaceName: String, webURL: URL?, port: Int) -> URL? {
        guard (1...65_535).contains(port) else { return nil }
        guard let slug = safeSubdomainSlug(codespaceName: codespaceName, webURL: webURL) else { return nil }
        var components = URLComponents()
        components.scheme = "https"
        components.host = "\(slug)-\(port).app.github.dev"
        return components.url
    }

    static func safeSubdomainSlug(codespaceName: String, webURL: URL?) -> String? {
        let candidate: String
        let trimmedName = codespaceName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedName.isEmpty {
            candidate = trimmedName
        } else if let host = webURL?.host?.lowercased(), host.hasSuffix(".github.dev") {
            candidate = String(host.dropLast(".github.dev".count))
        } else {
            return nil
        }

        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-")
        guard !candidate.isEmpty,
              !candidate.hasPrefix("-"),
              !candidate.hasSuffix("-"),
              candidate.unicodeScalars.allSatisfy({ allowed.contains($0) }) else {
            return nil
        }
        return candidate.lowercased()
    }
}

/// Persists user-pinned port numbers per Codespace name.
enum CodespacePinnedPortsStore {
    private static let keyPrefix = "ide.codespace.pinnedPorts."

    static func ports(forCodespaceName name: String, defaults: UserDefaults = .standard) -> [Int] {
        let key = storageKey(for: name)
        let stored = defaults.array(forKey: key) as? [Int] ?? []
        return Array(Set(stored.filter { (1...65_535).contains($0) })).sorted()
    }

    @discardableResult
    static func addPort(_ port: Int, forCodespaceName name: String, defaults: UserDefaults = .standard) -> [Int] {
        guard (1...65_535).contains(port) else {
            return ports(forCodespaceName: name, defaults: defaults)
        }
        var current = Set(ports(forCodespaceName: name, defaults: defaults))
        current.insert(port)
        let updated = current.sorted()
        defaults.set(updated, forKey: storageKey(for: name))
        return updated
    }

    @discardableResult
    static func removePort(_ port: Int, forCodespaceName name: String, defaults: UserDefaults = .standard) -> [Int] {
        var current = Set(ports(forCodespaceName: name, defaults: defaults))
        current.remove(port)
        let updated = current.sorted()
        defaults.set(updated, forKey: storageKey(for: name))
        return updated
    }

    private static func storageKey(for name: String) -> String {
        keyPrefix + name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }
}

/// JSONC helper shared by `.devcontainer/devcontainer.json` and `.vscode/tasks.json`.
enum JSONCStripper {
    /// Removes `//` line comments, `/* ... */` block comments, and trailing
    /// commas before `}` or `]` while preserving string contents intact.
    static func stripCommentsAndTrailingCommas(_ text: String) -> String {
        var withoutComments = ""
        var inString = false
        var escaped = false
        var index = text.startIndex

        while index < text.endIndex {
            let ch = text[index]
            if inString {
                withoutComments.append(ch)
                if escaped {
                    escaped = false
                } else if ch == "\\" {
                    escaped = true
                } else if ch == "\"" {
                    inString = false
                }
                index = text.index(after: index)
                continue
            }

            if ch == "\"" {
                inString = true
                withoutComments.append(ch)
                index = text.index(after: index)
                continue
            }

            if ch == "/", text.index(after: index) < text.endIndex {
                let next = text[text.index(after: index)]
                if next == "/" {
                    while index < text.endIndex && text[index] != "\n" {
                        index = text.index(after: index)
                    }
                    continue
                }
                if next == "*" {
                    var cursor = text.index(index, offsetBy: 2)
                    while cursor < text.endIndex {
                        let nextIdx = text.index(after: cursor)
                        if text[cursor] == "*", nextIdx < text.endIndex, text[nextIdx] == "/" {
                            cursor = text.index(cursor, offsetBy: 2)
                            break
                        }
                        cursor = nextIdx
                    }
                    index = cursor
                    continue
                }
            }

            withoutComments.append(ch)
            index = text.index(after: index)
        }

        // Strip trailing commas before `}` or `]`.
        var cleaned = ""
        inString = false
        escaped = false
        var i = withoutComments.startIndex
        while i < withoutComments.endIndex {
            let ch = withoutComments[i]
            if inString {
                cleaned.append(ch)
                if escaped {
                    escaped = false
                } else if ch == "\\" {
                    escaped = true
                } else if ch == "\"" {
                    inString = false
                }
                i = withoutComments.index(after: i)
                continue
            }
            if ch == "\"" {
                inString = true
                cleaned.append(ch)
                i = withoutComments.index(after: i)
                continue
            }
            if ch == "," {
                var lookahead = withoutComments.index(after: i)
                while lookahead < withoutComments.endIndex && withoutComments[lookahead].isWhitespace {
                    lookahead = withoutComments.index(after: lookahead)
                }
                if lookahead < withoutComments.endIndex,
                   withoutComments[lookahead] == "}" || withoutComments[lookahead] == "]" {
                    i = withoutComments.index(after: i)
                    continue
                }
            }
            cleaned.append(ch)
            i = withoutComments.index(after: i)
        }

        return cleaned
    }
}

/// Parsed summary of a repository's `.devcontainer/devcontainer.json` or `.devcontainer.json`.
struct CodespaceDevcontainerSummary: Equatable, Hashable {
    let name: String?
    let image: String?
    let forwardPorts: [Int]
    let postCreateCommand: String?
    let postStartCommand: String?
    let extensionCount: Int

    static func parseJSONC(_ text: String) -> CodespaceDevcontainerSummary? {
        let cleaned = JSONCStripper.stripCommentsAndTrailingCommas(text)
        guard let data = cleaned.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }

        let name = (root["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let image = (root["image"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)

        var ports: Set<Int> = []
        if let rawPorts = root["forwardPorts"] as? [Any] {
            for item in rawPorts {
                if let intPort = item as? Int, (1...65_535).contains(intPort) {
                    ports.insert(intPort)
                } else if let strPort = item as? String, let parsed = CodespacePortURLBuilder.parsePort(strPort) {
                    ports.insert(parsed)
                }
            }
        }

        let postCreate = parseCommand(root["postCreateCommand"])
        let postStart = parseCommand(root["postStartCommand"])

        let customizations = root["customizations"] as? [String: Any]
        let vscode = customizations?["vscode"] as? [String: Any]
        let extensions = vscode?["extensions"] as? [String] ?? []

        return CodespaceDevcontainerSummary(
            name: name?.isEmpty == false ? name : nil,
            image: image?.isEmpty == false ? image : nil,
            forwardPorts: ports.sorted(),
            postCreateCommand: postCreate,
            postStartCommand: postStart,
            extensionCount: extensions.count
        )
    }

    static func load(from workspace: Workspace) -> CodespaceDevcontainerSummary? {
        for candidate in [".devcontainer/devcontainer.json", ".devcontainer.json"] {
            let file = CodeFile(workspace: workspace, relativePath: candidate)
            if let text = try? file.readText(), let parsed = parseJSONC(text) {
                return parsed
            }
        }
        return nil
    }

    private static func parseCommand(_ value: Any?) -> String? {
        if let single = value as? String {
            let trimmed = single.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }
        if let parts = value as? [String], !parts.isEmpty {
            return parts.joined(separator: " ")
        }
        return nil
    }
}

/// Pure-Foundation task definition inspector for `.vscode/tasks.json` & `.ide/tasks.json`.
enum CodespaceRepoTasks {
    struct TaskItem: Identifiable, Equatable, Hashable {
        let id: String
        let label: String
        let command: String
    }

    static func parseTasksJSONC(_ text: String) -> [TaskItem] {
        let cleaned = JSONCStripper.stripCommentsAndTrailingCommas(text)
        guard let data = cleaned.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let list = root["tasks"] as? [[String: Any]] else {
            return []
        }

        return list.enumerated().compactMap { index, entry in
            let label = (entry["label"] as? String)
                ?? (entry["name"] as? String)
                ?? (entry["command"] as? String)
            guard let label, !label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                return nil
            }
            var command = (entry["command"] as? String) ?? ""
            if let args = entry["args"] as? [String], !args.isEmpty {
                let formattedArgs = args.map { arg in
                    arg.contains(" ") ? "\"\(arg)\"" : arg
                }
                command += " " + formattedArgs.joined(separator: " ")
            }
            let trimmedCommand = command.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmedCommand.isEmpty else { return nil }
            return TaskItem(id: "\(index)-\(label)", label: label, command: trimmedCommand)
        }
    }

    static func load(from workspace: Workspace) -> [TaskItem] {
        for candidate in [".ide/tasks.json", ".vscode/tasks.json"] {
            let file = CodeFile(workspace: workspace, relativePath: candidate)
            if let text = try? file.readText() {
                let tasks = parseTasksJSONC(text)
                if !tasks.isEmpty { return tasks }
            }
        }
        return []
    }
}

enum CodespaceFormatting {
    static func ownerAndRepo(from fullName: String?) -> (owner: String, repo: String)? {
        guard let fullName else { return nil }
        let parts = fullName
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .split(separator: "/", maxSplits: 1)
            .map(String.init)
        guard parts.count == 2, !parts[0].isEmpty, !parts[1].isEmpty else { return nil }
        return (parts[0], parts[1])
    }

    static func machineSpecLine(
        displayName: String?,
        cpus: Int?,
        memoryInBytes: Int64?,
        storageInBytes: Int64?,
        os: String?
    ) -> String? {
        var parts: [String] = []
        if let displayName, !displayName.isEmpty {
            parts.append(displayName)
        } else {
            if let cpus, cpus > 0 { parts.append("\(cpus)-core") }
            if let memoryInBytes, memoryInBytes > 0 {
                let gb = Double(memoryInBytes) / 1_073_741_824
                if gb >= 1 {
                    parts.append("\(Int(gb.rounded())) GB RAM")
                }
            }
        }
        if let storageInBytes, storageInBytes > 0 {
            let gb = Int((Double(storageInBytes) / 1_073_741_824).rounded())
            if gb > 0 { parts.append("\(gb) GB disk") }
        }
        if let os, !os.isEmpty {
            parts.append(os.capitalized)
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    static func gitSummaryLine(
        ref: String?,
        ahead: Int?,
        behind: Int?,
        hasUncommitted: Bool?,
        hasUnpushed: Bool?
    ) -> String? {
        var parts: [String] = []
        if let ref, !ref.isEmpty { parts.append(ref) }
        if let ahead, ahead > 0 { parts.append("\(ahead) ahead") }
        if let behind, behind > 0 { parts.append("\(behind) behind") }
        if hasUncommitted == true { parts.append("uncommitted") }
        else if hasUnpushed == true, (ahead ?? 0) == 0 { parts.append("unpushed") }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}
