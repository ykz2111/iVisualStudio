import Foundation

// Pull-caller regression suite.
//
// The pull paths are where a local edit can be lost, so they are exercised end
// to end: a temporary workspace on disk, a controlled remote on the other side,
// and an assertion on what survived the pull.
//
//   swift build --package-path ios
//   swift run --package-path ios PullCallerTests
//
// No simulator, network, credential or host key is required. The remote is a
// fake transport; the workspace is a temporary directory that is removed at the
// end of the run.

// MARK: - Assertion helper

private var assertionCount = 0

private func check(_ condition: Bool, _ message: String) {
    assertionCount += 1
    guard condition else {
        FileHandle.standardError.write(Data("FAIL: \(message)\n".utf8))
        exit(1)
    }
}

private func checkEqual<T: Equatable>(_ actual: T, _ expected: T, _ message: String) {
    check(actual == expected, "\(message) — expected \(expected), got \(actual)")
}

// MARK: - Fake GitHub remote

/// A controlled GitHub remote: a tree of blobs, keyed by blob id, plus the
/// base version of each file so a three-way comparison is possible.
///
/// `unavailableBlobs` names blob ids that fail to fetch. That is how the
/// "the base version is gone" case is produced.
private actor FakeGitHub: GitHubTransport {
    /// blob id -> content
    var blobs: [String: String]
    /// path -> blob id
    var tree: [String: String]
    var commitSHA: String
    var treeSHA: String
    var unavailableBlobs: Set<String> = []

    init(
        blobs: [String: String],
        tree: [String: String],
        commitSHA: String = "head-commit",
        treeSHA: String = "head-tree"
    ) {
        self.blobs = blobs
        self.tree = tree
        self.commitSHA = commitSHA
        self.treeSHA = treeSHA
    }

    func setBlob(_ id: String, _ text: String) {
        blobs[id] = text
    }

    func makeUnavailable(_ id: String) {
        unavailableBlobs.insert(id)
    }

    func head(owner: String, repo: String, branch: String) async throws -> GitHubClient.BranchHead {
        // BranchHead is Decodable only, so it is built from its JSON form.
        let json = """
        {"commit":{"sha":"\(commitSHA)","commit":{"tree":{"sha":"\(treeSHA)"}}}}
        """
        return try JSONDecoder().decode(GitHubClient.BranchHead.self, from: Data(json.utf8))
    }

    func tree(owner: String, repo: String, sha: String) async throws -> [GitHubClient.TreeEntry] {
        // TreeEntry is Decodable only, so it is built from its JSON form.
        let entries = tree.keys.sorted().map { path -> String in
            let blob = tree[path] ?? ""
            let size = blobs[blob]?.utf8.count ?? 0
            return """
            {"path":"\(path)","mode":"100644","type":"blob","sha":"\(blob)","size":\(size)}
            """
        }
        let json = "[" + entries.joined(separator: ",") + "]"
        return try JSONDecoder().decode([GitHubClient.TreeEntry].self, from: Data(json.utf8))
    }

    func blobText(owner: String, repo: String, sha: String) async throws -> String {
        if unavailableBlobs.contains(sha) {
            throw GitHubError.transport("The blob \(sha) could not be fetched.")
        }
        guard let text = blobs[sha] else {
            throw GitHubError.http(status: 404, message: "Not Found")
        }
        return text
    }
}

// MARK: - Fake SSH remote

/// A controlled host: a path -> text map, served through the same base64
/// framing the real transport uses.
private struct FakeSSH: SSHTransport {
    var files: [String: String] = [:]

    func run(_ command: String) async throws -> SSHConnection.CommandResult {
        if command.contains("find . -type f") {
            let listing = files.keys.sorted().joined(separator: "\n")
            return SSHConnection.CommandResult(exitStatus: 0, stdout: listing, stderr: "")
        }
        // The read path asks for `base64 < 'path'` for each file, separated by
        // `; echo;`.
        let wanted = Self.paths(in: command)
        var encoded: [String] = []
        for path in wanted {
            if let text = files[path] {
                encoded.append(Data(text.utf8).base64EncodedString())
            } else {
                encoded.append("")
            }
        }
        return SSHConnection.CommandResult(exitStatus: 0, stdout: encoded.joined(separator: "\n"), stderr: "")
    }

    /// Pulls the quoted paths out of a `base64 < 'x' 2>/dev/null` command list.
    private static func paths(in command: String) -> [String] {
        var found: [String] = []
        var rest = Substring(command)
        while let range = rest.range(of: "base64 < ") {
            rest = rest[range.upperBound...]
            guard rest.first == "'" else { continue }
            rest = rest.dropFirst()
            guard let end = rest.firstIndex(of: "'") else { break }
            found.append(String(rest[rest.startIndex..<end]))
            rest = rest[end...]
        }
        return found
    }
}

// MARK: - Workspace fixture

private struct Fixture {
    let root: URL
    let folder: URL

    /// Points the workspace storage at a fresh temporary directory and returns
    /// the folder that holds `id`'s files.
    init(workspaceID: String = WorkspaceSyncTests.githubID) throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("pull-caller-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        WorkspaceStorage.rootOverride = root
        folder = WorkspaceStorage.workspaceDirectory(for: workspaceID)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    func write(_ path: String, _ text: String) throws {
        let url = folder.appendingPathComponent(path)
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try text.write(to: url, atomically: true, encoding: .utf8)
    }

    func read(_ path: String) -> String? {
        WorkspaceStorage.readText(folder.appendingPathComponent(path))
    }

    func exists(_ path: String) -> Bool {
        FileManager.default.fileExists(atPath: folder.appendingPathComponent(path).path)
    }

    func cleanup() {
        WorkspaceStorage.rootOverride = nil
        try? FileManager.default.removeItem(at: root)
    }
}

// MARK: - Suite

@main
enum WorkspaceSyncTests {
    static let githubID = "github:acme/widgets@main"

    static func main() async throws {
        try await changedFileCases()
        try await deletionCases()
        try await unavailableBaseIsolation()
        try await sshPullCases()

        print("Passed \(assertionCount) pull-caller assertions")
    }

    // MARK: Changed files

    /// Every changed-file shape, driven through the real pull caller: a local
    /// edit must survive, a remote-only change must land, and a divergence
    /// must be reported rather than resolved silently.
    private static func changedFileCases() async throws {
        struct Case {
            let name: String
            let base: String
            let local: String
            let remote: String
            let expectedLocal: String
            let expectedConflict: Bool
        }

        let cases = [
            Case(
                name: "local-only edit survives",
                base: "base", local: "local edit", remote: "base",
                expectedLocal: "local edit", expectedConflict: false
            ),
            Case(
                name: "remote-only change applies",
                base: "base", local: "base", remote: "remote edit",
                expectedLocal: "remote edit", expectedConflict: false
            ),
            Case(
                name: "divergent change conflicts and keeps local",
                base: "base", local: "local edit", remote: "remote edit",
                expectedLocal: "local edit", expectedConflict: true
            ),
            Case(
                name: "identical edits converge without conflict",
                base: "base", local: "same edit", remote: "same edit",
                expectedLocal: "same edit", expectedConflict: false
            ),
            Case(
                name: "untouched file is left alone",
                base: "base", local: "base", remote: "base",
                expectedLocal: "base", expectedConflict: false
            )
        ]

        for test in cases {
            let fixture = try Fixture()
            defer { fixture.cleanup() }
            try fixture.write("app.txt", test.local)

            let remote = FakeGitHub(
                blobs: ["base-sha": test.base, "remote-sha": test.remote],
                tree: ["app.txt": "remote-sha"]
            )
            let binding = GitHubBinding(
                owner: "acme",
                repo: "widgets",
                branch: "main",
                baseCommit: "old-commit",
                baseTree: "old-tree",
                blobs: ["app.txt": "base-sha"]
            )

            let result = try await WorkspaceSync.shared.pullGitHub(binding: binding, transport: remote)
            checkEqual(
                fixture.read("app.txt"),
                test.expectedLocal,
                "\(test.name): local content"
            )
            checkEqual(
                result.conflicts,
                test.expectedConflict ? ["app.txt"] : [],
                "\(test.name): conflicts"
            )
            // The baseline moves to the remote version whether or not there was
            // a conflict: the device has seen that version.
            checkEqual(
                result.binding.blobs["app.txt"],
                "remote-sha",
                "\(test.name): tracked baseline"
            )
            checkEqual(
                result.binding.baseCommit,
                "head-commit",
                "\(test.name): base commit advanced"
            )
        }

        // A file that exists only on the remote is created on the device.
        do {
            let fixture = try Fixture()
            defer { fixture.cleanup() }

            let remote = FakeGitHub(
                blobs: ["new-sha": "brand new"],
                tree: ["new.txt": "new-sha"]
            )
            let binding = GitHubBinding(
                owner: "acme",
                repo: "widgets",
                branch: "main",
                baseCommit: "old-commit",
                baseTree: "old-tree",
                blobs: [:]
            )

            let result = try await WorkspaceSync.shared.pullGitHub(binding: binding, transport: remote)
            checkEqual(
                fixture.read("new.txt"),
                "brand new",
                "a file that existed only on the remote was created"
            )
            checkEqual(result.conflicts, [], "a new remote file did not conflict")
            checkEqual(
                result.binding.blobs["new.txt"],
                "new-sha",
                "the new remote file's baseline was recorded"
            )
        }
    }

    // MARK: Deletions

    /// A remote deletion removes the local file only when the device never
    /// touched it. A local edit survives the deletion and is reported.
    private static func deletionCases() async throws {
        // Untouched file: the deletion applies.
        do {
            let fixture = try Fixture()
            defer { fixture.cleanup() }
            try fixture.write("gone.txt", "base")

            let remote = FakeGitHub(blobs: ["base-sha": "base"], tree: [:])
            let binding = GitHubBinding(
                owner: "acme",
                repo: "widgets",
                branch: "main",
                baseCommit: "old-commit",
                baseTree: "old-tree",
                blobs: ["gone.txt": "base-sha"]
            )

            let result = try await WorkspaceSync.shared.pullGitHub(binding: binding, transport: remote)
            check(!fixture.exists("gone.txt"), "remote deletion removed the untouched local file")
            checkEqual(result.conflicts, [], "remote deletion reported no conflict")
            checkEqual(
                result.binding.blobs["gone.txt"],
                nil,
                "remote deletion cleared the tracked baseline"
            )
        }

        // Locally edited file: the deletion must not erase the edit.
        do {
            let fixture = try Fixture()
            defer { fixture.cleanup() }
            try fixture.write("gone.txt", "local edit")

            let remote = FakeGitHub(blobs: ["base-sha": "base"], tree: [:])
            let binding = GitHubBinding(
                owner: "acme",
                repo: "widgets",
                branch: "main",
                baseCommit: "old-commit",
                baseTree: "old-tree",
                blobs: ["gone.txt": "base-sha"]
            )

            let result = try await WorkspaceSync.shared.pullGitHub(binding: binding, transport: remote)
            checkEqual(
                fixture.read("gone.txt"),
                "local edit",
                "remote deletion kept the local edit"
            )
            checkEqual(result.conflicts, ["gone.txt"], "remote deletion of an edited file conflicted")
        }

        // The base version is gone and the file was edited locally: still a
        // conflict, and the edit still survives.
        do {
            let fixture = try Fixture()
            defer { fixture.cleanup() }
            try fixture.write("gone.txt", "local edit")

            let remote = FakeGitHub(blobs: [:], tree: [:])
            await remote.makeUnavailable("base-sha")
            let binding = GitHubBinding(
                owner: "acme",
                repo: "widgets",
                branch: "main",
                baseCommit: "old-commit",
                baseTree: "old-tree",
                blobs: ["gone.txt": "base-sha"]
            )

            let result = try await WorkspaceSync.shared.pullGitHub(binding: binding, transport: remote)
            checkEqual(
                fixture.read("gone.txt"),
                "local edit",
                "an unavailable base did not erase the local edit"
            )
            checkEqual(result.conflicts, ["gone.txt"], "an unavailable base conflicted")
        }
    }

    // MARK: Unavailable base, other files unaffected

    /// The important one: one file whose base version cannot be fetched must
    /// not stop the other files from syncing. The pull continues, the other
    /// file's remote change lands, and the affected file is reported.
    private static func unavailableBaseIsolation() async throws {
        let fixture = try Fixture()
        defer { fixture.cleanup() }
        try fixture.write("affected.txt", "local edit")
        try fixture.write("healthy.txt", "base")

        let remote = FakeGitHub(
            blobs: [
                "affected-base": "base",
                "affected-remote": "remote edit",
                "healthy-base": "base",
                "healthy-remote": "remote edit"
            ],
            tree: ["affected.txt": "affected-remote", "healthy.txt": "healthy-remote"]
        )
        // The base version of the affected file cannot be fetched.
        await remote.makeUnavailable("affected-base")

        let binding = GitHubBinding(
            owner: "acme",
            repo: "widgets",
            branch: "main",
            baseCommit: "old-commit",
            baseTree: "old-tree",
            blobs: ["affected.txt": "affected-base", "healthy.txt": "healthy-base"]
        )

        let result = try await WorkspaceSync.shared.pullGitHub(binding: binding, transport: remote)

        // The unaffected file still synced.
        checkEqual(
            fixture.read("healthy.txt"),
            "remote edit",
            "an unavailable base on one file did not stop another file from syncing"
        )
        // The affected file kept its local edit and was reported.
        checkEqual(
            fixture.read("affected.txt"),
            "local edit",
            "the file with an unavailable base kept its local edit"
        )
        checkEqual(
            result.conflicts,
            ["affected.txt"],
            "only the file with an unavailable base conflicted"
        )
        // The healthy file's baseline advanced; the affected one did not
        // pretend it knew the remote version.
        checkEqual(
            result.binding.blobs["healthy.txt"],
            "healthy-remote",
            "the unaffected file's baseline advanced"
        )
    }

    // MARK: SSH pull

    /// The host-side pull. The rule is the mirror image of the GitHub one: a
    /// file the device never touched takes the host's version, a file changed
    /// on both sides is reported and keeps the device's copy, and the host
    /// pulling a file does not delete it on the device.
    private static func sshPullCases() async throws {
        let workspaceID = "ssh:user@example.com:22/work/app"

        // Remote-only change lands; a file edited on both sides conflicts.
        do {
            let fixture = try Fixture(workspaceID: workspaceID)
            defer { fixture.cleanup() }
            let folder = fixture.folder
            try "base".write(
                to: folder.appendingPathComponent("settled.txt"),
                atomically: true,
                encoding: .utf8
            )
            try "local edit".write(
                to: folder.appendingPathComponent("both.txt"),
                atomically: true,
                encoding: .utf8
            )
            WorkspaceLibrary.saveMirror(
                [
                    "settled.txt": WorkspaceStorage.digest("base"),
                    "both.txt": WorkspaceStorage.digest("base")
                ],
                id: workspaceID
            )

            let host = FakeSSH(files: [
                "settled.txt": "remote edit",
                "both.txt": "remote edit"
            ])
            let binding = SSHBinding(
                host: "example.com",
                port: 22,
                username: "user",
                remotePath: "/work/app"
            )

            let conflicts = try await WorkspaceSync.shared.pullSSH(
                workspaceID: workspaceID,
                binding: binding,
                transport: host
            )

            checkEqual(
                WorkspaceStorage.readText(folder.appendingPathComponent("settled.txt")),
                "remote edit",
                "host-only change applied"
            )
            checkEqual(
                WorkspaceStorage.readText(folder.appendingPathComponent("both.txt")),
                "local edit",
                "a file changed on both sides kept the device's copy"
            )
            checkEqual(
                conflicts.map(\.path),
                ["both.txt"],
                "only the file changed on both sides conflicted"
            )
            checkEqual(
                conflicts.first?.current,
                "local edit",
                "the conflict carries the device's text"
            )
            checkEqual(
                conflicts.first?.mirrored,
                "remote edit",
                "the conflict carries the host's text"
            )
            // The mirror records the host's version, so a second pull does not
            // report the same conflict again.
            let mirror = WorkspaceLibrary.mirror(id: workspaceID)
            checkEqual(
                mirror["both.txt"],
                WorkspaceStorage.digest("remote edit"),
                "the mirror moved to the host's version"
            )
        }

        // An edit made only on this device survives a pull: the host's older
        // version must not overwrite it.
        do {
            let fixture = try Fixture(workspaceID: workspaceID)
            defer { fixture.cleanup() }
            let folder = fixture.folder
            try "local edit".write(
                to: folder.appendingPathComponent("mine.txt"),
                atomically: true,
                encoding: .utf8
            )
            WorkspaceLibrary.saveMirror(
                ["mine.txt": WorkspaceStorage.digest("base")],
                id: workspaceID
            )

            let host = FakeSSH(files: ["mine.txt": "base"])
            let binding = SSHBinding(
                host: "example.com",
                port: 22,
                username: "user",
                remotePath: "/work/app"
            )

            let conflicts = try await WorkspaceSync.shared.pullSSH(
                workspaceID: workspaceID,
                binding: binding,
                transport: host
            )

            checkEqual(
                WorkspaceStorage.readText(folder.appendingPathComponent("mine.txt")),
                "local edit",
                "a device-only edit survived the pull"
            )
            checkEqual(
                conflicts.map(\.path),
                ["mine.txt"],
                "the device-only edit was reported as a conflict"
            )
            checkEqual(
                conflicts.first?.current,
                "local edit",
                "the conflict carries the device's text"
            )
        }

        // A file deleted on the host is left alone on the device: the pull
        // mirrors the host, it does not delete anything.
        do {
            let fixture = try Fixture(workspaceID: workspaceID)
            defer { fixture.cleanup() }
            let folder = fixture.folder
            try "base".write(
                to: folder.appendingPathComponent("removed.txt"),
                atomically: true,
                encoding: .utf8
            )
            WorkspaceLibrary.saveMirror(
                ["removed.txt": WorkspaceStorage.digest("base")],
                id: workspaceID
            )

            // The host no longer lists the file.
            let host = FakeSSH(files: [:])
            let binding = SSHBinding(
                host: "example.com",
                port: 22,
                username: "user",
                remotePath: "/work/app"
            )

            let conflicts = try await WorkspaceSync.shared.pullSSH(
                workspaceID: workspaceID,
                binding: binding,
                transport: host
            )

            check(
                FileManager.default.fileExists(atPath: folder.appendingPathComponent("removed.txt").path),
                "a file deleted on the host was not deleted on the device"
            )
            checkEqual(conflicts, [], "a host-side deletion did not conflict")
        }
    }
}
