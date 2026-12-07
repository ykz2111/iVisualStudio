import SwiftUI

enum GitProvider: String, CaseIterable, Hashable, Identifiable {
    case github
    case gitlab

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .github: return "GitHub"
        case .gitlab: return "GitLab"
        }
    }

    var reposTitle: String {
        switch self {
        case .github: return "Repositories"
        case .gitlab: return "Projects"
        }
    }

    var requestsTitle: String {
        switch self {
        case .github: return "Pull requests"
        case .gitlab: return "Merge requests"
        }
    }

    var cloudWorkspaceTitle: String {
        switch self {
        case .github: return "Codespaces"
        case .gitlab: return "Workspaces"
        }
    }

    var accentColor: Color {
        switch self {
        case .github: return IDETheme.azure
        case .gitlab: return IDETheme.coral
        }
    }

    var oauthProvider: OAuthSessionStore.Provider {
        switch self {
        case .github: return .github
        case .gitlab: return .gitlab
        }
    }
}

enum CloneMode: String, CaseIterable, Hashable, Identifiable {
    case publicRepo = "Public"
    case https = "HTTPS"
    case ssh = "SSH"

    var id: String { rawValue }
}

enum SSHHostTrustState: Equatable, Hashable {
    case untrusted(fingerprint: String)
    case trusted(fingerprint: String)
    case changedKeyWarning(expected: String, actual: String)
}

enum WelcomeRoute: Hashable {
    case providerHub(GitProvider)
    case clone(CloneMode)
    case authHTTPS
    case authSSH
    case repoManage(GitProvider)
    case codespacesHub
}

struct ManagedRepo: Identifiable, Hashable {
    enum Visibility: String, Hashable {
        case `public` = "Public"
        case `private` = "Private"
        case `internal` = "Internal"
    }

    let id: String
    var name: String
    var owner: String
    var visibility: Visibility
    var isArchived: Bool
    var defaultBranch: String
    var cloneURL: String

    var fullName: String { "\(owner)/\(name)" }
}
