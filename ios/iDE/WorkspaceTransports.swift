import Foundation

/// The read surface `WorkspaceSync` needs from a remote workspace.
///
/// `GitHubClient` and `SSHConnection` are the production implementations. The
/// protocols exist so the pull paths can be driven by a fake remote in tests:
/// a pull is the one operation where "what did the other side send" decides
/// whether a local edit survives, and that decision must be checkable without
/// a network or a host key.

/// Read-only Git data, as the pull path uses it.
protocol GitHubTransport: Sendable {
    func head(owner: String, repo: String, branch: String) async throws -> GitHubClient.BranchHead
    func tree(owner: String, repo: String, sha: String) async throws -> [GitHubClient.TreeEntry]
    func blobText(owner: String, repo: String, sha: String) async throws -> String
}

/// A remote shell that can run one-shot commands.
protocol SSHTransport: Sendable {
    func run(_ command: String) async throws -> SSHConnection.CommandResult
}
