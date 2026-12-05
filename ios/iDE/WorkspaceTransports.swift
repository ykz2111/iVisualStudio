import Foundation

/// Read-only Git data, as the pull path uses it.
protocol GitHubTransport: Sendable {
    func head(owner: String, repo: String, branch: String) async throws -> GitHubClient.BranchHead
    func tree(owner: String, repo: String, sha: String) async throws -> [GitHubClient.TreeEntry]
    func blobText(owner: String, repo: String, sha: String) async throws -> String
}

/// A remote shell that can run one-shot commands.
protocol SSHTransport: Sendable {
    func run(_ command: String) async throws -> SSHConnection.CommandResult
    func run(_ command: String, stdin: String?) async throws -> SSHConnection.CommandResult
}

extension SSHTransport {
    func run(_ command: String, stdin: String?) async throws -> SSHConnection.CommandResult {
        guard stdin == nil else { throw SSHError.transport("This SSH transport cannot send command input.") }
        return try await run(command)
    }
}
