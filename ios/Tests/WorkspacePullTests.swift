import Foundation

@main
private enum WorkspacePullTests {
    static func main() async throws {
        let sync = WorkspaceSync()
        try await testGitHub(sync)
        try await testSSH(sync)
    }

    private static func testGitHub(_ sync: WorkspaceSync) async throws {
        let repo = "pull-test-\(UUID())"
        let folder = WorkspaceStorage.workspaceDirectory(for: "github:owner/\(repo)@main")
        try WorkspaceStorage.ensureDirectory(folder)
        defer { try? FileManager.default.removeItem(at: folder) }

        let cases: [PullCase] = [
            .init("local-only", local: "local", remote: "base", expected: "local"),
            .init("unchanged", local: "base", remote: "base", expected: "base"),
            .init("remote-only", local: "base", remote: "remote", expected: "remote"),
            .init("divergent", local: "local", remote: "remote", expected: "local", conflict: true),
            .init("convergent", local: "same", remote: "same", expected: "same"),
            .init("delete-clean", local: "base", remote: nil, expected: nil),
            .init("delete-edited", local: "local", remote: nil, expected: "local", conflict: true),
            .init("delete-missing", local: nil, remote: nil, expected: nil),
            .init("delete-base-unavailable", local: "local", remote: nil, expected: "local", conflict: true, baseAvailable: false),
            .init("change-base-unavailable", local: "local", remote: "remote", expected: "local", conflict: true, baseAvailable: false),
            .init("sync-after-base-failure", local: "base", remote: "remote", expected: "remote")
        ]
        var baseline: [String: String] = [:]
        var expectedBaseline: [String: String] = [:]
        var blobs: [String: String] = [:]
        var missing: Set<String> = []
        var entries: [GitHubClient.TreeEntry] = []
        for test in cases {
            let baseSHA = "base-\(test.path)"
            baseline[test.path] = baseSHA
            if test.baseAvailable { blobs[baseSHA] = "base" } else { missing.insert(baseSHA) }
            if let local = test.local {
                try WorkspaceStorage.write(local, to: folder.appendingPathComponent(test.path))
            }
            if let remote = test.remote {
                let sha = remote == "base" ? baseSHA : "head-\(test.path)"
                blobs[sha] = remote
                entries.append(.init(path: test.path, mode: "100644", type: "blob", sha: sha, size: remote.utf8.count))
                expectedBaseline[test.path] = sha
            }
        }
        let binding = GitHubBinding(owner: "owner", repo: repo, branch: "main", baseCommit: "old-commit", baseTree: "old-tree", blobs: baseline)
        let result = try await sync.pullGitHub(binding: binding, transport: GitHubRemote(entries: entries, blobs: blobs, missing: missing))
        for test in cases {
            try expectFile(test.expected, test.path, in: folder)
        }
        precondition(result.conflicts.sorted() == cases.filter(\.conflict).map(\.path).sorted(), "GitHub conflicts: \(result.conflicts)")
        precondition(result.binding.blobs == expectedBaseline, "GitHub blob baselines: \(result.binding.blobs)")
        precondition(result.binding.baseCommit == "new-commit" && result.binding.baseTree == "new-tree", "GitHub head baseline did not advance")
        print("GitHub: \(cases.count) cases passed in one pull")
    }

    private static func testSSH(_ sync: WorkspaceSync) async throws {
        let id = "ssh-pull-test-\(UUID())"
        let folder = WorkspaceStorage.workspaceDirectory(for: id)
        try WorkspaceStorage.ensureDirectory(folder)
        defer {
            try? FileManager.default.removeItem(at: folder)
            try? FileManager.default.removeItem(at: WorkspaceStorage.mirrorFile(for: id))
        }
        let cases: [PullCase] = [
            .init("unchanged", local: "base", remote: "base", expected: "base"),
            .init("remote-only", local: "base", remote: "remote", expected: "remote"),
            .init("divergent", local: "local", remote: "remote", expected: "local", conflict: true)
        ]
        var mirror: [String: String] = [:]
        var expectedMirror: [String: String] = [:]
        var remoteFiles: [(String, String)] = []
        for test in cases {
            if let local = test.local {
                try WorkspaceStorage.write(local, to: folder.appendingPathComponent(test.path))
            }
            if let remote = test.remote {
                mirror[test.path] = WorkspaceStorage.digest("base")
                expectedMirror[test.path] = WorkspaceStorage.digest(remote)
                remoteFiles.append((test.path, remote))
            }
        }
        WorkspaceLibrary.saveMirror(mirror, id: id)
        let binding = SSHBinding(host: "example.invalid", port: 22, username: "test", remotePath: "/workspace")
        let conflicts = try await sync.pullSSH(workspaceID: id, binding: binding, transport: SSHRemote(files: remoteFiles))
        for test in cases {
            try expectFile(test.expected, test.path, in: folder)
        }
        precondition(conflicts.map(\.path) == ["divergent.txt"], "SSH conflicts: \(conflicts)")
        precondition(conflicts.first?.current == "local" && conflicts.first?.mirrored == "remote", "SSH conflict sides do not match")
        precondition(WorkspaceLibrary.mirror(id: id) == expectedMirror, "SSH mirror baselines do not match")
        print("SSH: \(cases.count) cases passed in one pull")
    }

    private static func expectFile(_ expected: String?, _ path: String, in folder: URL) throws {
        let file = folder.appendingPathComponent(path)
        if let expected {
            let actual = try String(contentsOf: file, encoding: .utf8)
            precondition(actual == expected, "\(path): expected \(expected), got \(actual)")
        } else {
            precondition(!FileManager.default.fileExists(atPath: file.path), "\(path): should be absent")
        }
    }
}

private struct PullCase {
    let path: String
    let local: String?
    let remote: String?
    let expected: String?
    let conflict: Bool
    let baseAvailable: Bool

    init(_ name: String, local: String?, remote: String?, expected: String?, conflict: Bool = false, baseAvailable: Bool = true) {
        path = name + ".txt"
        self.local = local
        self.remote = remote
        self.expected = expected
        self.conflict = conflict
        self.baseAvailable = baseAvailable
    }
}

private struct GitHubRemote: GitHubTransport {
    let entries: [GitHubClient.TreeEntry]
    let blobs: [String: String]
    let missing: Set<String>

    func head(owner: String, repo: String, branch: String) async throws -> GitHubClient.BranchHead {
        .init(commit: .init(sha: "new-commit", commit: .init(tree: .init(sha: "new-tree"))))
    }

    func tree(owner: String, repo: String, sha: String) async throws -> [GitHubClient.TreeEntry] {
        precondition(sha == "new-tree")
        return entries
    }

    func blobText(owner: String, repo: String, sha: String) async throws -> String {
        if missing.contains(sha) { throw GitHubError.http(status: 404, message: "Base unavailable") }
        guard let text = blobs[sha] else { preconditionFailure("Unexpected blob request: \(sha)") }
        return text
    }
}

private struct SSHRemote: SSHTransport {
    let files: [(String, String)]

    func run(_ command: String) async throws -> SSHConnection.CommandResult {
        let stdout: String
        if command.contains("find . -type f") {
            stdout = files.map(\.0).joined(separator: "\n")
        } else {
            let reads = files.map { "base64 < '\($0.0)' 2>/dev/null | tr -d '\\n'" }.joined(separator: "; echo; ")
            precondition(command == "cd '/workspace' && ( \(reads) )", "Unexpected SSH command: \(command)")
            stdout = files.map { Data($0.1.utf8).base64EncodedString() }.joined(separator: "\n")
        }
        return .init(exitStatus: 0, stdout: stdout, stderr: "")
    }
}
