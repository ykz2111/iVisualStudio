import Foundation

@main
private enum WorkspacePullTests {
    static func main() async throws {
        let sync = WorkspaceSync()
        try testCompleteGitHubTree()
        try await testGitHub(sync)
        try await testSSH(sync)
        try await testSSHWriteAndRetry(sync)
    }

    private static func testCompleteGitHubTree() throws {
        let decoder = JSONDecoder()
        let partial = try decoder.decode(
            GitHubClient.TreeReply.self, from: Data(#"{"tree":[],"truncated":true}"#.utf8)
        )
        let complete = try decoder.decode(
            GitHubClient.TreeReply.self, from: Data(#"{"tree":[],"truncated":false}"#.utf8)
        )
        let entries = try complete.completeEntries()
        precondition(entries.isEmpty, "A complete empty tree should be accepted")
        do {
            _ = try partial.completeEntries()
            preconditionFailure("An incomplete tree may be misread as remote deletions")
        } catch GitHubError.transport {
            print("GitHub: truncated tree rejected")
        }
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
            .init("local-only", local: "local", remote: "base", expected: "local"),
            .init("unchanged", local: "base", remote: "base", expected: "base"),
            .init("remote-only", local: "base", remote: "remote", expected: "remote"),
            .init("convergent", local: "same", remote: "same", expected: "same"),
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
                expectedMirror[test.path] = WorkspaceStorage.digest(test.conflict ? "base" : remote)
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

    private static func testSSHWriteAndRetry(_ sync: WorkspaceSync) async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("iDE-shell-tests-\(UUID())")
        try WorkspaceStorage.ensureDirectory(root)
        let previousRoot = WorkspaceStorage.rootOverride
        WorkspaceStorage.rootOverride = root.appendingPathComponent("mirror")
        defer {
            WorkspaceStorage.rootOverride = previousRoot
            try? FileManager.default.removeItem(at: root)
        }

        let host = root.appendingPathComponent("host")
        let bare = root.appendingPathComponent("bare")
        let shell = LocalShell(root: root)
        _ = try shell.checked("git init -q --initial-branch=main host")
        let id = "ssh-write-test"
        let workspace = WorkspaceStorage.workspaceDirectory(for: id)
        let binding = SSHBinding(host: "example.invalid", port: 22, username: "test", remotePath: host.path)
        let script = "selected.sh"
        let conflict = "changed.txt"
        let staged = "already-staged.txt"
        let baseline = "base\n"
        for path in [script, conflict, staged] {
            try WorkspaceStorage.write(baseline, to: host.appendingPathComponent(path))
            try WorkspaceStorage.write(baseline, to: workspace.appendingPathComponent(path))
        }
        _ = try shell.checked("cd host && chmod +x selected.sh && git add . && git -c user.name=Fixture -c user.email=fixture@example.invalid commit -qm base")
        try WorkspaceLibrary.writeMirror(
            Dictionary(uniqueKeysWithValues: [script, conflict, staged].map { ($0, WorkspaceStorage.digest(baseline)) }),
            id: id
        )
        let edit = String(repeating: "# edit\n", count: 25_000)
        try WorkspaceStorage.write(edit, to: workspace.appendingPathComponent(script))
        try WorkspaceStorage.write("device changed\n", to: workspace.appendingPathComponent(conflict))
        try WorkspaceStorage.write("host changed\n", to: host.appendingPathComponent(conflict))
        let conflicts = try await sync.pullSSH(workspaceID: id, binding: binding, transport: shell)
        precondition(conflicts.map(\.path) == [conflict], "Only a divergent edit should conflict")
        let changes = try await sync.localSSHChanges(workspaceID: id).sorted { $0.path > $1.path }
        do {
            _ = try await sync.pushSSH(workspaceID: id, binding: binding, changes: changes, transport: shell)
            preconditionFailure("Sending a host edit must require an explicit pull first")
        } catch SSHError.transport(let reason) {
            precondition(reason.contains(conflict), "The error must identify the conflicted file")
        }
        try expectFile(edit, script, in: host)
        try expectFile("host changed\n", conflict, in: host)
        precondition(FileManager.default.isExecutableFile(atPath: host.appendingPathComponent(script).path))
        let mirror = WorkspaceLibrary.mirror(id: id)
        precondition(mirror[script] == WorkspaceStorage.digest(edit) && mirror[conflict] == WorkspaceStorage.digest(baseline))

        try WorkspaceStorage.write("staged edit\n", to: host.appendingPathComponent(staged))
        _ = try shell.checked("cd host && git add already-staged.txt")
        let pushFailure: WorkspaceSync.SSHPushFailure
        do {
            _ = try await sync.sshGitCommit(
                binding: binding, workspaceID: id, message: "Selected edit", paths: [script], transport: shell
            )
            preconditionFailure("A push without a configured remote must report a retryable failure")
        } catch let failure as WorkspaceSync.SSHPushFailure {
            pushFailure = failure
        }
        let committed = try shell.checked("cd host && git show --format= --name-only HEAD")
        let stillStaged = try shell.checked("cd host && git diff --cached --name-only")
        precondition(committed == script && stillStaged == staged, "Commit selected paths and leave other staged files alone")

        _ = try shell.checked("git init -q --bare bare")
        _ = try shell.checked("cd host && git remote add origin \(WorkspaceSync.quote(bare.path)) && git config branch.main.remote origin && git config branch.main.merge refs/heads/main")
        _ = try await sync.retrySSHPush(binding: binding, workspaceID: id, failure: pushFailure, transport: shell)
        let revision = try shell.checked("git --git-dir=bare rev-parse main")
        let count = try shell.checked("cd host && git rev-list --count HEAD")
        precondition(revision == pushFailure.revision && count == "2", "Retry must push the original commit without creating a second commit")
        print("SSH: guarded writes, executable mode, selected commit, and push-only retry passed")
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
            precondition(command.hasPrefix("cd '/workspace'") && files.allSatisfy {
                command.contains("base64 < '\($0.0)'")
            }, "Unexpected SSH command: \(command)")
            stdout = files.map { Data($0.1.utf8).base64EncodedString() }.joined(separator: "\n")
        }
        return .init(exitStatus: 0, stdout: stdout, stderr: "")
    }
}

private struct LocalShell: SSHTransport {
    let root: URL

    func run(_ command: String) async throws -> SSHConnection.CommandResult {
        try execute(command, stdin: nil)
    }

    func run(_ command: String, stdin: String?) async throws -> SSHConnection.CommandResult {
        try execute(command, stdin: stdin)
    }

    func checked(_ command: String) throws -> String {
        let result = try execute(command, stdin: nil)
        guard result.succeeded else { throw SSHError.commandFailed(result.combined) }
        return result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func execute(_ command: String, stdin: String?) throws -> SSHConnection.CommandResult {
        let process = Process()
        let output = Pipe()
        let input = root.appendingPathComponent("stdin")
        defer { try? FileManager.default.removeItem(at: input) }
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", command]
        process.currentDirectoryURL = root
        process.standardOutput = output
        process.standardError = output
        if let stdin {
            try Data(stdin.utf8).write(to: input)
            process.standardInput = try FileHandle(forReadingFrom: input)
        }
        try process.run()
        let bytes = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return .init(exitStatus: Int(process.terminationStatus), stdout: String(decoding: bytes, as: UTF8.self), stderr: "")
    }
}
