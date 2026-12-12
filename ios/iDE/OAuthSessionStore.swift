import Foundation

/// OAuth credentials stay in the Keychain. Refreshes are serialized per provider so
/// rotating refresh tokens cannot be used twice by concurrent workspace requests.
actor OAuthSessionStore {
    static let shared = OAuthSessionStore()

    enum Provider: String {
        case github, codespaces, gitlab

        var account: String { "oauth.\(rawValue)" }
    }

    struct Credential: Codable, Equatable {
        let accessToken: String
        let refreshToken: String?
        let expiresAt: Date?
        let clientID: String

        init(accessToken: String, refreshToken: String?, expiresIn: Int?, clientID: String) {
            self.accessToken = accessToken
            self.refreshToken = refreshToken
            self.expiresAt = expiresIn.map { Date().addingTimeInterval(TimeInterval($0)) }
            self.clientID = clientID
        }
    }

    enum Failure: LocalizedError {
        case notSignedIn
        case expired
        case changed

        var errorDescription: String? {
            switch self {
            case .notSignedIn: return "Sign in to this provider in Connections first."
            case .expired: return "Your OAuth session expired. Sign in again in Connections."
            case .changed: return "The account changed during refresh. Try again."
            }
        }
    }

    private var refreshes: [Provider: Task<Credential, Error>] = [:]

    static func hasCredential(for provider: Provider) -> Bool {
        KeychainStore.read(provider.account) != nil || legacyToken(for: provider) != nil
    }

    private static func legacyToken(for provider: Provider) -> String? {
        switch provider {
        case .github: return KeychainStore.read(KeychainStore.githubTokenAccount)
        case .codespaces: return KeychainStore.read(CodespacesClient.tokenAccount)
        case .gitlab: return nil
        }
    }

    func save(_ credential: Credential, for provider: Provider) throws {
        let data = try JSONEncoder().encode(credential)
        guard let value = String(data: data, encoding: .utf8) else { throw KeychainStore.KeychainError.encoding }
        try KeychainStore.save(value, for: provider.account)
        removeLegacy(for: provider)
    }

    func signOut(_ provider: Provider) {
        refreshes[provider]?.cancel()
        refreshes[provider] = nil
        KeychainStore.remove(provider.account)
        removeLegacy(for: provider)
    }

    func token(for provider: Provider) async throws -> String {
        // Beta scope: a GitLab credential left by an earlier build is neither refreshed nor used.
        if provider == .gitlab, !BetaScope.nativeGitLabEnabled { throw Failure.notSignedIn }
        guard let credential = stored(for: provider) else {
            if let legacy = Self.legacyToken(for: provider), !legacy.isEmpty { return legacy }
            throw Failure.notSignedIn
        }
        if let expiresAt = credential.expiresAt, expiresAt <= Date().addingTimeInterval(60) {
            guard let refreshToken = credential.refreshToken else { throw Failure.expired }
            if refreshes[provider] == nil {
                refreshes[provider] = Task {
                    switch provider {
                    case .github, .codespaces:
                        return try await CodespacesClient().refresh(clientID: credential.clientID, token: refreshToken)
                    case .gitlab:
                        return try await GitLabOAuthClient().refresh(clientID: credential.clientID, token: refreshToken)
                    }
                }
            }
            guard let task = refreshes[provider] else { throw Failure.expired }
            do {
                let renewed = try await task.value
                guard stored(for: provider) == credential else {
                    refreshes[provider] = nil
                    if let replacement = stored(for: provider) { return replacement.accessToken }
                    throw Failure.changed
                }
                try save(renewed, for: provider)
                refreshes[provider] = nil
                return renewed.accessToken
            } catch {
                refreshes[provider] = nil
                throw error
            }
        }
        return credential.accessToken
    }

    private func stored(for provider: Provider) -> Credential? {
        guard let value = KeychainStore.read(provider.account), let data = value.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(Credential.self, from: data)
    }

    private func removeLegacy(for provider: Provider) {
        switch provider {
        case .github: KeychainStore.remove(KeychainStore.githubTokenAccount)
        case .codespaces: KeychainStore.remove(CodespacesClient.tokenAccount)
        case .gitlab: break
        }
    }
}
