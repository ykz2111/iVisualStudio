import Foundation

/// The transport-facing half of a workspace: clone, pull, list changes, diff,
/// commit and push. GitHub goes through REST (blobs → tree → commit → ref);
/// SSH keeps a local mirror and pushes back with `git` on the host. Both paths
/// end at the same three calls the Git screen makes.
actor WorkspaceSync {
    static let shared = WorkspaceSync()

    private var sessions: [String: SSHConnection] = [:]
    private var githubWritesInProgress: Set<String> = []
    private var sshWritesInProgress: Set<String> = []
    private var sshSessionGeneration = 0

    // MARK: GitHub

    /// Copies the branch's text files into the workspace folder and records the
    /// blob ids, so a later commit only has to send what changed.
    func cloneGitHub(owner: String, repo: String, branch: String) async throws -> (binding: GitHubBinding, name: String) {
        guard let token = GitHubClient.storedToken, !token.isEmpty else { throw GitHubError.notSignedIn }
        let client = GitHubClient(token: token)
        let repository = try await client.repository(owner: owner, repo: repo)
        let branchName = branch.isEmpty ? repository.defaultBranch : branch

        let id = "github:\(owner)/\(repo)@\(branchName)"
        guard githubWritesInProgress.insert(id).inserted else {
            throw GitHubError.transport("Wait for this workspace's current sync to finish.")
        }
        defer { githubWritesInProgress.remove(id) }

        let folder = WorkspaceStorage.workspaceDirectory(for: id)
        try WorkspaceStorage.ensureDirectory(WorkspaceStorage.root)
        if FileManager.default.fileExists(atPath: folder.path) {
            let library = WorkspaceLibrary.load()
            if library.isArchived(id: id), let binding = library.githubBinding(id: id) {
                return (binding, library.github.first { $0.id == id }?.name ?? repo)
            }
            throw GitHubError.workspaceAlreadyExists
        }
        let head = try await client.head(owner: owner, repo: repo, branch: branchName)
        let tree = try await client.tree(owner: owner, repo: repo, sha: head.treeSHA)
        let stagingFolder = WorkspaceStorage.root.appendingPathComponent(".clone-\(UUID().uuidString)", isDirectory: true)
        try WorkspaceStorage.ensureDirectory(stagingFolder)
        defer { try? FileManager.default.removeItem(at: stagingFolder) }

        var blobs: [String: String] = [:]
        var fileWriteError: Error?
        var fetchError: String?
        let candidates = tree.filter { entry in
            entry.type == "blob" && entry.mode != "120000" &&
                Self.isSafeRelativePath(entry.path) && (entry.size ?? 0) <= 400_000
        }

        // Fetch in batches so a large repository does not open hundreds of
        // sockets at once.
        for batch in candidates.chunked(into: 8) {
            await withTaskGroup(of: (String, String?, String?).self) { group in
                for entry in batch {
                    group.addTask {
                        do {
                            return (entry.path, try await client.blobText(owner: owner, repo: repo, sha: entry.sha), nil)
                        } catch let error as GitHubError {
                            if case .notText = error { return (entry.path, nil, nil) }
                            return (entry.path, nil, error.localizedDescription)
                        } catch {
                            return (entry.path, nil, error.localizedDescription)
                        }
                    }
                }
                for await (path, text, error) in group {
                    if let error {
                        fetchError = error
                        continue
                    }
                    guard let text else { continue }
                    do {
                        try WorkspaceStorage.write(text, to: stagingFolder.appendingPathComponent(path))
                        blobs[path] = batch.first { $0.path == path }?.sha ?? ""
                    } catch {
                        fileWriteError = error
                    }
                }
            }
        }
        if let fileWriteError { throw fileWriteError }
        if let fetchError { throw GitHubError.transport(fetchError) }
        try FileManager.default.moveItem(at: stagingFolder, to: folder)

        let binding = GitHubBinding(
            owner: owner,
            repo: repo,
            branch: branchName,
            baseCommit: head.commitSHA,
            baseTree: head.treeSHA,
            blobs: blobs
        )
        return (binding, repo)
    }

    /// Pulls files that changed on the branch since the last sync. Files edited
    /// on this device that also changed upstream are reported, not overwritten.
    func pullGitHub(binding: GitHubBinding) async throws -> (binding: GitHubBinding, conflicts: [String]) {
        guard let token = GitHubClient.storedToken, !token.isEmpty else { throw GitHubError.notSignedIn }
        return try await pullGitHub(binding: binding, transport: GitHubClient(token: token))
    }

    /// The pull itself, over an injectable transport, so the decision that keeps
    /// a local edit alive can be checked without a network.
    func pullGitHub(
        binding: GitHubBinding,
        transport: GitHubTransport
    ) async throws -> (binding: GitHubBinding, conflicts: [String]) {
        let id = "github:\(binding.owner)/\(binding.repo)@\(binding.branch)"
        guard githubWritesInProgress.insert(id).inserted else {
            throw GitHubError.transport("Wait for this workspace's current sync to finish.")
        }
        defer { githubWritesInProgress.remove(id) }

        let client = transport
        let head = try await client.head(owner: binding.owner, repo: binding.repo, branch: binding.branch)
        guard head.commitSHA != binding.baseCommit else { return (binding, []) }

        let tree = try await client.tree(owner: binding.owner, repo: binding.repo, sha: head.treeSHA)
        let folder = WorkspaceStorage.workspaceDirectory(for: id)

        var updated = binding
        var conflicts: [String] = []
        let presentPaths = Set(tree.compactMap { entry in
            entry.type == "blob" && Self.isSafeRelativePath(entry.path) ? entry.path : nil
        })
        let candidates = tree.filter { entry in
            entry.type == "blob" && entry.mode != "120000" &&
                Self.isSafeRelativePath(entry.path) && (entry.size ?? 0) <= 400_000
        }

        // A remote deletion must not erase an edit that exists only on this device.
        for (path, baseSHA) in binding.blobs where !presentPaths.contains(path) {
            let resolution = try await GitHubPullResolver.resolveDeletion(
                localURL: folder.appendingPathComponent(path),
                baseSHA: baseSHA,
                fetchBase: { try await client.blobText(owner: binding.owner, repo: binding.repo, sha: $0) }
            )
            if resolution.conflict { conflicts.append(path) }
            updated.blobs[path] = resolution.trackedSHA
        }

        for entry in candidates where binding.blobs[entry.path] != entry.sha {
            let localURL = folder.appendingPathComponent(entry.path)
            let remoteText: String
            do {
                remoteText = try await client.blobText(owner: binding.owner, repo: binding.repo, sha: entry.sha)
            } catch let error as GitHubError {
                if case .notText = error {
                    conflicts.append(entry.path)
                    updated.blobs[entry.path] = nil
                    continue
                }
                throw error
            }

            let resolution = try await GitHubPullResolver.resolveChanged(
                localURL: localURL,
                remoteText: remoteText,
                remoteSHA: entry.sha,
                baselineSHA: binding.blobs[entry.path],
                fetchBase: { try await client.blobText(owner: binding.owner, repo: binding.repo, sha: $0) }
            )
            if resolution.conflict { conflicts.append(entry.path) }
            updated.blobs[entry.path] = resolution.trackedSHA
        }

        updated.baseCommit = head.commitSHA
        updated.baseTree = head.treeSHA
        return (updated, conflicts)
    }

    /// Local files that differ from the last sync, with both sides loaded.
    func changes(binding: GitHubBinding) async throws -> [PendingChange] {
        let id = "github:\(binding.owner)/\(binding.repo)@\(binding.branch)"
        let folder = WorkspaceStorage.workspaceDirectory(for: id)
        let lookup = try TrackedFileLookup(in: folder)
        let localPaths = WorkspaceStorage.textFiles(under: folder)
        let client = GitHubClient.storedToken.flatMap { $0.isEmpty ? nil : GitHubClient(token: $0) }
        var changes: [PendingChange] = []

        for path in localPaths {
            guard let current = WorkspaceStorage.readText(folder.appendingPathComponent(path)) else { continue }
            guard let baseSHA = binding.blobs[path] else {
                changes.append(PendingChange(path: path, status: .added, current: current, baseSHA: nil, mirrored: nil))
                continue
            }
            if let client,
               let base = try? await client.blobText(owner: binding.owner, repo: binding.repo, sha: baseSHA),
               base.utf8.elementsEqual(current.utf8) {
                continue
            }
            changes.append(PendingChange(path: path, status: .modified, current: current, baseSHA: baseSHA, mirrored: nil))
        }

        try lookup.forEachMissing(in: binding.blobs, excluding: localPaths) { path, sha in
            changes.append(PendingChange(path: path, status: .deleted, current: "", baseSHA: sha, mirrored: nil))
        }

        return changes.sorted { $0.path < $1.path }
    }

    /// Sends blobs, a tree, a commit and the ref update, then re-reads the branch
    /// so the workspace knows its new base.
    func commitGitHub(binding: GitHubBinding, message: String, paths: [String]) async throws -> GitHubBinding {
        guard let token = GitHubClient.storedToken, !token.isEmpty else { throw GitHubError.notSignedIn }
        let client = GitHubClient(token: token)
        let id = "github:\(binding.owner)/\(binding.repo)@\(binding.branch)"
        guard githubWritesInProgress.insert(id).inserted else {
            throw GitHubError.transport("Wait for this workspace's current sync to finish.")
        }
        defer { githubWritesInProgress.remove(id) }

        let all = try await changes(binding: binding)
        let selected = all.filter { paths.contains($0.path) }
        guard !selected.isEmpty else { throw GitHubError.emptyChange }

        let treeEntries = try await client.tree(owner: binding.owner, repo: binding.repo, sha: binding.baseTree)
        let baseEntries = Dictionary(grouping: treeEntries, by: \.path)
        var entries: [[String: Any]] = []
        var newBlobs = binding.blobs

        for change in selected {
            let existing = baseEntries[change.path]?.first
            let mode = existing?.mode ?? "100644"
            if let existing,
               existing.type != "blob" || change.baseSHA != existing.sha || (mode != "100644" && mode != "100755") {
                throw GitHubError.transport("The remote entry for \(change.path) is outside the editable mirror. Pull before committing this path.")
            }
            switch change.status {
            case .deleted:
                entries.append(["path": change.path, "mode": mode, "type": "blob", "sha": NSNull()])
                newBlobs[change.path] = nil
            case .added, .modified:
                let blob = try await client.createBlob(owner: binding.owner, repo: binding.repo, text: change.current)
                entries.append(["path": change.path, "mode": mode, "type": "blob", "sha": blob])
                newBlobs[change.path] = blob
            }
        }

        let tree = try await client.createTree(
            owner: binding.owner,
            repo: binding.repo,
            baseTree: binding.baseTree,
            entries: entries
        )
        let commit = try await client.createCommit(
            owner: binding.owner,
            repo: binding.repo,
            message: message,
            tree: tree,
            parents: [binding.baseCommit]
        )
        try await client.updateRef(owner: binding.owner, repo: binding.repo, branch: binding.branch, sha: commit)

        var updated = binding
        updated.baseCommit = commit
        updated.baseTree = tree
        updated.blobs = newBlobs
        return updated
    }

    func baseText(binding: GitHubBinding, path: String) async throws -> String {
        guard let sha = binding.blobs[path] else { return "" }
        guard let token = GitHubClient.storedToken, !token.isEmpty else { throw GitHubError.notSignedIn }
        let client = GitHubClient(token: token)
        return try await client.blobText(owner: binding.owner, repo: binding.repo, sha: sha)
    }

    // MARK: SSH

    /// Mirrors a remote directory into the workspace folder and records the
    /// digests, so later writes know what the remote last looked like.
    func connectSSH(
        host: String,
        port: Int,
        username: String,
        remotePath: String,
        auth: SSHConnection.Auth,
        trustedFingerprint: String? = nil,
        allowSharedCredential: Bool = false
    ) async throws -> (name: String, fingerprint: String, files: [String]) {
        let sessionGeneration = sshSessionGeneration
        let library = WorkspaceLibrary.load()
        let id = "ssh:\(username)@\(host):\(port)/\(remotePath)"
        let folder = WorkspaceStorage.workspaceDirectory(for: id)
        try WorkspaceStorage.ensureDirectory(WorkspaceStorage.root)
        let folderExists = FileManager.default.fileExists(atPath: folder.path)
        let hasDifferentTrustedHost = library.ssh.contains {
            $0.host != host && KeychainStore.read(KeychainStore.sshFingerprintAccount(for: $0.id)) != nil
        }
        if WorkspaceLibrary.requiresSharedCredentialConsent(
            allowShared: allowSharedCredential,
            usesGlobal: Self.usesGlobalSSHAuth(auth),
            hasDifferentTrustedHost: hasDifferentTrustedHost
        ) {
            throw SSHError.sharedCredential(host: host)
        }
        let known = trustedFingerprint ?? KeychainStore.read(KeychainStore.sshFingerprintAccount(for: id))
        let connection = try await SSHConnection.open(
            host: host,
            port: port,
            username: username,
            auth: auth,
            knownFingerprint: known
        )
        guard sessionGeneration == sshSessionGeneration else {
            await connection.close()
            throw SSHError.transport("The SSH session was cancelled. Reconnect from Connections.")
        }

        let existing = library.sshEntry(id: id)
        if WorkspaceLibrary.canReenroll(existing: existing, folderExists: folderExists), let existing {
            // Explicit re-enrollment preserves local edits and upgrades legacy credentials.
            let previous = sessions.updateValue(connection, forKey: id)
            await previous?.close()
            return (existing.name, connection.fingerprint, WorkspaceLibrary.mirror(id: id).keys.sorted())
        }
        guard !folderExists else {
            await connection.close()
            throw SSHError.workspaceAlreadyExists
        }

        do {
            let listing = try await connection.run(
                "cd \(Self.quote(remotePath)) || exit 9; find . -type f -size -400k 2>/dev/null | sed 's|^\\./||' | head -2500"
            )
            guard listing.succeeded else {
                throw SSHError.commandFailed(listing.combined)
            }

            let paths = listing.stdout
                .components(separatedBy: .newlines)
                .filter { path in
                    Self.isSafeRelativePath(path) &&
                        !path.split(separator: "/").contains { WorkspaceContent.ignoredDirectoryNames.contains(String($0)) }
                }

            let stagingFolder = WorkspaceStorage.root.appendingPathComponent(".ssh-clone-\(UUID().uuidString)", isDirectory: true)
            try WorkspaceStorage.ensureDirectory(stagingFolder)
            defer { try? FileManager.default.removeItem(at: stagingFolder) }

            let contents = try await readRemote(paths: paths, remotePath: remotePath, transport: connection)
            guard sessionGeneration == sshSessionGeneration else {
                throw SSHError.transport("The SSH session was cancelled. Reconnect from Connections.")
            }
            var mirror: WorkspaceLibrary.Mirror = [:]
            for (path, text) in contents {
                guard let text, WorkspaceContent.isLikelyTextPath(path) else { continue }
                try WorkspaceStorage.write(text, to: stagingFolder.appendingPathComponent(path))
                mirror[path] = WorkspaceStorage.digest(text)
            }
            try FileManager.default.moveItem(at: stagingFolder, to: folder)
            do {
                try WorkspaceLibrary.writeMirror(mirror, id: id)
            } catch {
                try? FileManager.default.removeItem(at: folder)
                throw error
            }

            sessions[id] = connection
            let name = (remotePath as NSString).lastPathComponent
            return (name.isEmpty ? host : name, connection.fingerprint, Array(mirror.keys).sorted())
        } catch {
            await connection.close()
            throw error
        }
    }

    /// Runs a command on an already-connected SSH workspace, for the terminal
    /// sheet, the task runner and ports.
    func sshRun(workspaceID: String, command: String, onChunk: @MainActor @escaping (String, Bool) -> Void) async throws -> SSHConnection.CommandResult {
        guard let connection = sshConnection(workspaceID: workspaceID) else {
            throw SSHError.transport("The SSH session was closed. Reconnect from Connections.")
        }
        return try await connection.runStreaming(command, onChunk: onChunk)
    }

    func sshConnection(workspaceID: String) -> SSHConnection? {
        guard let connection = sessions[workspaceID], connection.isActive else { return nil }
        return connection
    }

    /// Re-opens a cached session that was dropped (relaunch, network change)
    /// before the terminal or a task runs on it.
    func ensureSSHSession(workspaceID: String, binding: SSHBinding) async throws {
        _ = try await requireSession(workspaceID: workspaceID, binding: binding)
    }

    /// One cheap round trip, for the connection pill.
    func sshLatency(workspaceID: String, binding: SSHBinding) async throws -> Int {
        let connection = try await requireSession(workspaceID: workspaceID, binding: binding)
        return try await connection.latencyProbe()
    }

    /// Opens a long-lived remote process (a language server) on a workspace.
    func sshByteStream(
        workspaceID: String,
        binding: SSHBinding,
        command: String,
        onBytes: @MainActor @escaping (Data, Bool) -> Void
    ) async throws -> SSHConnection.StreamHandle {
        let connection = try await requireSession(workspaceID: workspaceID, binding: binding)
        return try await connection.openStream(command, onBytes: onBytes)
    }

    func openSSHShell(
        workspaceID: String,
        binding: SSHBinding,
        columns: Int,
        rows: Int,
        onBytes: @MainActor @escaping (Data, Bool) -> Void
    ) async throws -> SSHConnection.StreamHandle {
        let connection = try await requireSession(workspaceID: workspaceID, binding: binding)
        return try await connection.openShell(columns: columns, rows: rows, onBytes: onBytes)
    }

    func githubLatency(owner: String, repo: String, branch: String) async throws -> Int {
        guard let token = GitHubClient.storedToken, !token.isEmpty else { throw GitHubError.notSignedIn }
        let started = Date()
        _ = try await GitHubClient(token: token).head(owner: owner, repo: repo, branch: branch)
        return max(Int(Date().timeIntervalSince(started) * 1000), 1)
    }

    func disconnectSSH(workspaceID: String) async {
        guard let connection = sessions.removeValue(forKey: workspaceID) else { return }
        await connection.close()
    }

    func disconnectAllSSH() async {
        sshSessionGeneration += 1
        let connections = Array(sessions.values)
        sessions.removeAll()
        for connection in connections {
            await connection.close()
        }
    }

    /// Pulls whatever changed on the host since the last mirror into the folder.
    func pullSSH(workspaceID: String, binding: SSHBinding) async throws -> [PendingChange] {
        let connection = try await requireSession(workspaceID: workspaceID, binding: binding)
        return try await pullSSH(workspaceID: workspaceID, binding: binding, transport: connection)
    }

    /// The pull itself, over an injectable transport, so the "edited here and
    /// on the host" rule can be checked without a host.
    func pullSSH(
        workspaceID: String,
        binding: SSHBinding,
        transport: SSHTransport
    ) async throws -> [PendingChange] {
        guard sshWritesInProgress.insert(workspaceID).inserted else {
            throw SSHError.transport("Wait for this workspace's current sync to finish.")
        }
        defer { sshWritesInProgress.remove(workspaceID) }

        let mirror = WorkspaceLibrary.mirror(id: workspaceID)
        let folder = WorkspaceStorage.workspaceDirectory(for: workspaceID)
        let lookup = try TrackedFileLookup(in: folder)

        let listing = try await transport.run(
            "cd \(Self.quote(binding.remotePath)) || exit 9; find . -type f -size -400k 2>/dev/null | sed 's|^\\./||' | head -2500"
        )
        guard listing.succeeded else { throw SSHError.commandFailed(listing.combined) }
        let paths = listing.stdout
            .components(separatedBy: .newlines)
            .filter { path in
                Self.isSafeRelativePath(path) &&
                    !path.split(separator: "/").contains { WorkspaceContent.ignoredDirectoryNames.contains(String($0)) }
            }

        var conflicts: [PendingChange] = []
        var updatedMirror = mirror
        let contents = try await readRemote(paths: paths, remotePath: binding.remotePath, transport: transport)

        do {
            for (path, text) in contents {
                guard let text, WorkspaceContent.isLikelyTextPath(path) else { continue }
                let localURL = folder.appendingPathComponent(path)
                let remoteDigest = WorkspaceStorage.digest(text)
                let baseline = mirror[path]
                if baseline == remoteDigest { continue }

                if try lookup.isMissing(path) {
                    if baseline == nil {
                        try WorkspaceStorage.write(text, to: localURL)
                    } else {
                        conflicts.append(PendingChange(path: path, status: .deleted, current: "", baseSHA: nil, mirrored: text))
                        continue
                    }
                } else {
                    guard let local = WorkspaceStorage.readText(localURL) else {
                        throw SSHError.transport("Could not read the local copy of \(path). The host version was left unapplied.")
                    }
                    let localDigest = WorkspaceStorage.digest(local)
                    if localDigest != remoteDigest {
                        if localDigest == baseline {
                            try WorkspaceStorage.write(text, to: localURL)
                        } else {
                            conflicts.append(PendingChange(path: path, status: .modified, current: local, baseSHA: nil, mirrored: text))
                            continue
                        }
                    }
                }
                // Only acknowledge the host version when both copies agree.
                // An unresolved conflict must still block sends and commits.
                updatedMirror[path] = remoteDigest
            }
        } catch {
            if updatedMirror != mirror { try WorkspaceLibrary.writeMirror(updatedMirror, id: workspaceID) }
            throw error
        }

        if updatedMirror != mirror { try WorkspaceLibrary.writeMirror(updatedMirror, id: workspaceID) }
        return conflicts
    }

    /// Files whose local text no longer matches the last mirror.
    func localSSHChanges(workspaceID: String) throws -> [PendingChange] {
        let folder = WorkspaceStorage.workspaceDirectory(for: workspaceID)
        let lookup = try TrackedFileLookup(in: folder)
        let mirror = WorkspaceLibrary.mirror(id: workspaceID)
        var changes: [PendingChange] = []

        let localPaths = WorkspaceStorage.textFiles(under: folder)

        for path in localPaths {
            guard let current = WorkspaceStorage.readText(folder.appendingPathComponent(path)) else { continue }
            guard let mirroredDigest = mirror[path] else {
                changes.append(PendingChange(path: path, status: .added, current: current, baseSHA: nil, mirrored: ""))
                continue
            }
            if WorkspaceStorage.digest(current) != mirroredDigest {
                changes.append(PendingChange(path: path, status: .modified, current: current, baseSHA: mirroredDigest, mirrored: nil))
            }
        }
        try lookup.forEachMissing(in: mirror, excluding: localPaths) { path, digest in
            changes.append(PendingChange(path: path, status: .deleted, current: "", baseSHA: digest, mirrored: nil))
        }
        return changes.sorted { $0.path < $1.path }
    }

    /// Writes edited files back to the host so the mirror stays truthful.
    func pushSSH(workspaceID: String, binding: SSHBinding, changes: [PendingChange]) async throws -> Int {
        let connection = try await requireSession(workspaceID: workspaceID, binding: binding)
        return try await pushSSH(workspaceID: workspaceID, binding: binding, changes: changes, transport: connection)
    }

    func pushSSH(
        workspaceID: String,
        binding: SSHBinding,
        changes: [PendingChange],
        transport: SSHTransport
    ) async throws -> Int {
        guard sshWritesInProgress.insert(workspaceID).inserted else {
            throw SSHError.transport("Wait for this workspace's current sync to finish.")
        }
        defer { sshWritesInProgress.remove(workspaceID) }
        return try await writeSSHChanges(workspaceID: workspaceID, binding: binding, changes: changes, transport: transport)
    }

    private func writeSSHChanges(
        workspaceID: String,
        binding: SSHBinding,
        changes: [PendingChange],
        transport: SSHTransport
    ) async throws -> Int {
        let folder = WorkspaceStorage.workspaceDirectory(for: workspaceID)
        let lookup = try TrackedFileLookup(in: folder)
        var mirror = WorkspaceLibrary.mirror(id: workspaceID)

        for change in changes {
            let path = change.path
            guard Self.isSafeRelativePath(path) else {
                throw SSHError.transport("Refresh the workspace before syncing \(path).")
            }
            let baseline = mirror[path]
            guard change.baseSHA == baseline else {
                throw SSHError.transport("The baseline for \(path) changed. Refresh the changes before sending.")
            }
            let target = Self.quote("./" + path)
            let parent = Self.quote("./" + (path as NSString).deletingLastPathComponent)
            let checkParents = Self.sshParentDirectories(of: path).map { "[ ! -L \(Self.quote("./" + $0)) ]" }
            let enter = (["cd \(Self.quote(binding.remotePath))"] + checkParents).joined(separator: " && ")
            let checkRegular = """
                if [ -L \(target) ]; then exit 73; fi
                if [ -e \(target) ] && [ ! -f \(target) ]; then exit 73; fi
                """
            // Read the actual byte hash on the host. A missing file has an empty digest.
            let readDigest = """
                digest=
                if [ -f \(target) ]; then
                    if command -v sha256sum >/dev/null 2>&1; then
                        digest=$(sha256sum < \(target)) || exit 74
                    elif command -v shasum >/dev/null 2>&1; then
                        digest=$(shasum -a 256 < \(target)) || exit 74
                    else
                        printf '%s\\n' 'The SSH host needs sha256sum or shasum to verify edits.' >&2
                        exit 74
                    fi
                    digest=${digest%% *}
                fi
                """

            let expected = Self.quote(baseline ?? "")
            let result: SSHConnection.CommandResult
            switch change.status {
            case .added, .modified:
                let text = try String(contentsOf: folder.appendingPathComponent(path), encoding: .utf8)
                guard text.utf8.elementsEqual(change.current.utf8) else {
                    throw SSHError.transport("The local copy of \(path) changed. Refresh the changes before sending.")
                }
                let nextDigest = WorkspaceStorage.digest(text)
                let encoded = Data(text.utf8).base64EncodedString()
                result = try await transport.run(
                    """
                    \(enter) || exit 73
                    verify_target() {
                        \(checkRegular)
                        \(readDigest)
                        [ "$digest" = \(Self.quote(nextDigest)) ] && exit 0
                        [ "$digest" = \(expected) ] || exit 73
                    }
                    verify_target
                    mkdir -p \(parent) || exit 74
                    temp=$(mktemp \(Self.quote("./" + path + ".ide-tmp.XXXXXX"))) || exit 74
                    trap 'rm -f "$temp"' EXIT
                    if [ -f \(target) ]; then cp -p \(target) "$temp" || exit 74; fi
                    base64 -d > "$temp" || exit 74
                    \((checkParents + ["true"]).joined(separator: " && ")) || exit 73
                    verify_target
                    mv -f "$temp" \(target)
                    """,
                    stdin: encoded
                )
                if result.succeeded { mirror[path] = nextDigest }
            case .deleted:
                guard baseline != nil, try lookup.isMissing(path) else {
                    throw SSHError.transport("Could not confirm deletion of \(path). Refresh the changes before syncing.")
                }
                result = try await transport.run(
                    """
                    \(enter) || exit 73
                    \(checkRegular)
                    \(readDigest)
                    [ -z "$digest" ] && exit 0
                    [ "$digest" = \(expected) ] || exit 73
                    rm -f \(target)
                    """
                )
                if result.succeeded { mirror[path] = nil }
            }
            if result.exitStatus == 73 {
                throw SSHError.transport("The host copy of \(path) changed or could not be verified. Pull before sending edits.")
            }
            guard result.succeeded else { throw SSHError.commandFailed(result.combined) }
            try WorkspaceLibrary.writeMirror(mirror, id: workspaceID)
        }

        return changes.count
    }

    private static func sshParentDirectories(of path: String) -> [String] {
        let components = path.split(separator: "/").dropLast()
        return components.indices.map { components[...$0].joined(separator: "/") }
    }

    /// Reads host-side Git changes and local mirror edits without sending files.
    /// The explicit commit action is the only Git-screen path that pushes edits.
    func sshGitStatus(binding: SSHBinding, workspaceID: String) async throws -> [PendingChange] {
        let pendingLocal = try localSSHChanges(workspaceID: workspaceID)
        let connection = try await requireSession(workspaceID: workspaceID, binding: binding)
        let status = try await connection.run(
            "cd \(Self.quote(binding.remotePath)) && git status --porcelain=v1 -z --untracked-files=all --no-renames"
        )
        guard status.succeeded else { throw SSHError.commandFailed(status.combined) }

        var remoteChanges: [PendingChange] = []
        for line in status.stdout.split(separator: "\0") where line.count > 3 {
            let code = String(line.prefix(2))
            let path = String(line.dropFirst(3))
            guard Self.isSafeRelativePath(path) else { continue }
            let changeStatus: PendingChange.Status
            if code.contains("D") {
                changeStatus = .deleted
            } else if code.contains("A") || code.contains("?") {
                changeStatus = .added
            } else {
                changeStatus = .modified
            }

            let current = try await connection.run(
                "cd \(Self.quote(binding.remotePath)) && cat \(Self.quote("./" + path)) 2>/dev/null | base64 | tr -d '\\n'"
            )
            let text = Data(base64Encoded: current.stdout.trimmingCharacters(in: .whitespacesAndNewlines))
                .flatMap { String(data: $0, encoding: .utf8) }
            let base = changeStatus == .added
                ? ""
                : (try await remoteGitText(connection: connection, remotePath: binding.remotePath, path: path) ?? "")
            remoteChanges.append(
                PendingChange(
                    path: path,
                    status: changeStatus,
                    current: text ?? "",
                    baseSHA: nil,
                    mirrored: base
                )
            )
        }

        let localPaths = Set(pendingLocal.map(\.path))
        let remotePaths = Set(remoteChanges.map(\.path))
        let overlapping = localPaths.intersection(remotePaths).sorted()
        guard overlapping.isEmpty else {
            throw SSHError.transport(
                "These files changed on both this device and the host: \(overlapping.joined(separator: ", ")). Pull from the host before committing."
            )
        }

        var changes = remoteChanges
        for change in pendingLocal {
            let base = change.status == .added
                ? ""
                : (try await remoteGitText(connection: connection, remotePath: binding.remotePath, path: change.path) ?? "")
            changes.append(
                PendingChange(
                    path: change.path,
                    status: change.status,
                    current: change.current,
                    baseSHA: nil,
                    mirrored: base
                )
            )
        }
        return changes.sorted { $0.path < $1.path }
    }

    func sshGitCommit(binding: SSHBinding, workspaceID: String, message: String, paths: [String]) async throws -> String {
        let connection = try await requireSession(workspaceID: workspaceID, binding: binding)
        return try await sshGitCommit(
            binding: binding, workspaceID: workspaceID, message: message, paths: paths, transport: connection
        )
    }

    func sshGitCommit(
        binding: SSHBinding, workspaceID: String, message: String, paths: [String], transport: SSHTransport
    ) async throws -> String {
        guard sshWritesInProgress.insert(workspaceID).inserted else {
            throw SSHError.transport("Wait for this workspace's current sync to finish.")
        }
        defer { sshWritesInProgress.remove(workspaceID) }

        guard !paths.isEmpty, paths.allSatisfy(Self.isSafeRelativePath) else {
            throw SSHError.transport("Select valid workspace files to commit.")
        }
        // Send any edit that has not reached the host yet, so the commit
        // contains what the editor shows.
        let selectedPaths = Set(paths)
        let pendingLocal = try localSSHChanges(workspaceID: workspaceID)
            .filter { selectedPaths.contains($0.path) }
        if !pendingLocal.isEmpty {
            _ = try await writeSSHChanges(workspaceID: workspaceID, binding: binding, changes: pendingLocal, transport: transport)
        }
        let quotedPaths = selectedPaths.sorted().map(Self.quote).joined(separator: " ")
        let commit = try await transport.run(
            """
            cd \(Self.quote(binding.remotePath)) || exit 74
            branch=$(git symbolic-ref --quiet HEAD) || exit 74
            for path in \(quotedPaths); do
                if [ -d "./$path" ] && [ ! -L "./$path" ]; then
                    printf '%s\\n' "The selected path is now a directory: $path" >&2
                    exit 74
                fi
            done
            git check-ref-format "$branch" &&
                git --literal-pathspecs add -A -- \(quotedPaths) &&
                git --literal-pathspecs -c user.name=iVisualStudio -c user.email=ide@localhost commit --only --quiet -m \(Self.quote(message)) -- \(quotedPaths) &&
                printf '%s\\n' "$branch" &&
                git rev-parse --verify HEAD
            """
        )
        guard commit.succeeded else { throw SSHError.commandFailed(commit.combined) }
        let lines = commit.stdout.split(whereSeparator: \.isNewline).suffix(2)
        guard lines.count == 2, let branch = lines.first, branch.hasPrefix("refs/heads/"),
              let revision = lines.last, revision.allSatisfy(\.isHexDigit), [40, 64].contains(revision.count) else {
            throw SSHError.transport("The commit succeeded on the host. Its revision could not be verified, so it was left for you to push from the host.")
        }
        return try await pushSSHCommit(binding: binding, revision: String(revision), branch: String(branch), transport: transport)
    }

    struct SSHPushFailure: LocalizedError {
        let revision: String
        let branch: String
        let reason: String

        var errorDescription: String? {
            "Committed \(revision.prefix(7)) on the host. Push failed: \(reason)"
        }
    }

    func retrySSHPush(binding: SSHBinding, workspaceID: String, failure: SSHPushFailure) async throws -> String {
        let connection = try await requireSession(workspaceID: workspaceID, binding: binding)
        return try await retrySSHPush(binding: binding, workspaceID: workspaceID, failure: failure, transport: connection)
    }

    func retrySSHPush(
        binding: SSHBinding, workspaceID: String, failure: SSHPushFailure, transport: SSHTransport
    ) async throws -> String {
        guard sshWritesInProgress.insert(workspaceID).inserted else {
            throw SSHError.transport("Wait for this workspace's current sync to finish.")
        }
        defer { sshWritesInProgress.remove(workspaceID) }
        return try await pushSSHCommit(binding: binding, revision: failure.revision, branch: failure.branch, transport: transport)
    }

    private func pushSSHCommit(binding: SSHBinding, revision: String, branch: String, transport: SSHTransport) async throws -> String {
        do {
            let push = try await transport.run(
                """
                cd \(Self.quote(binding.remotePath)) &&
                    [ "$(git symbolic-ref --quiet HEAD)" = \(Self.quote(branch)) ] &&
                    [ "$(git rev-parse --verify HEAD)" = \(Self.quote(revision)) ] || exit 75
                git push --porcelain 2>&1
                """
            )
            if push.exitStatus == 75 {
                throw SSHError.transport("The host is no longer on the committed branch and revision. Review and push the changes from the host.")
            }
            guard push.succeeded else { throw SSHError.commandFailed(push.combined) }
            return push.combined
        } catch {
            throw SSHPushFailure(revision: revision, branch: branch, reason: error.localizedDescription)
        }
    }

    // MARK: SSH plumbing

    private func remoteGitText(connection: SSHConnection, remotePath: String, path: String) async throws -> String? {
        let result = try await connection.run(
            "cd \(Self.quote(remotePath)) && git show \(Self.quote("HEAD:\(path)")) 2>/dev/null | base64 | tr -d '\\n'"
        )
        guard result.succeeded else { return nil }
        let encoded = result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        return Data(base64Encoded: encoded).flatMap { String(data: $0, encoding: .utf8) }
    }

    private func requireSession(workspaceID: String, binding: SSHBinding) async throws -> SSHConnection {
        let sessionGeneration = sshSessionGeneration
        if let connection = sshConnection(workspaceID: workspaceID) { return connection }
        if let stale = sessions.removeValue(forKey: workspaceID) {
            await stale.close()
            guard sessionGeneration == sshSessionGeneration else {
                throw SSHError.transport("The SSH session was cancelled. Reconnect from Connections.")
            }
            if let connection = sshConnection(workspaceID: workspaceID) { return connection }
        }
        let library = WorkspaceLibrary.load()
        guard let entry = library.sshEntry(id: workspaceID) else {
            throw SSHError.transport("This SSH workspace is no longer in the library.")
        }
        guard let auth = Self.storedSSHAuth(workspaceID: workspaceID) else {
            throw SSHError.transport("No SSH credential is stored for this workspace. Add one in Connections.")
        }
        let connection = try await SSHConnection.open(
            host: entry.host,
            port: entry.port,
            username: entry.username,
            auth: auth,
            knownFingerprint: KeychainStore.read(KeychainStore.sshFingerprintAccount(for: workspaceID))
        )
        guard sessionGeneration == sshSessionGeneration else {
            await connection.close()
            throw SSHError.transport("The SSH session was cancelled. Reconnect from Connections.")
        }
        if let current = sshConnection(workspaceID: workspaceID) {
            await connection.close()
            return current
        }
        if connection.migratedLegacyFingerprint {
            try? KeychainStore.save(connection.fingerprint, for: KeychainStore.sshFingerprintAccount(for: workspaceID))
        }
        let superseded = sessions.updateValue(connection, forKey: workspaceID)
        await superseded?.close()
        return connection
    }

    /// Automatic reconnects use only credentials explicitly saved for this workspace.
    static func storedSSHAuth(workspaceID: String) -> SSHConnection.Auth? {
        if let key = KeychainStore.read(KeychainStore.sshWorkspaceKeyAccount(for: workspaceID)), !key.isEmpty {
            return .privateKey(key)
        }
        if let password = KeychainStore.read(KeychainStore.sshWorkspacePasswordAccount(for: workspaceID)), !password.isEmpty {
            return .password(password)
        }
        return nil
    }

    private static func usesGlobalSSHAuth(_ auth: SSHConnection.Auth) -> Bool {
        switch auth {
        case .privateKey(let key):
            return !key.isEmpty && key == KeychainStore.read(KeychainStore.sshKeyAccount)
        case .password(let password):
            return !password.isEmpty && password == KeychainStore.read(KeychainStore.sshPasswordAccount)
        }
    }

    private func readRemote(
        paths: [String],
        remotePath: String,
        transport: SSHTransport
    ) async throws -> [(String, String?)] {
        var results: [(String, String?)] = []
        for batch in paths.chunked(into: 12) {
            let commands = batch.map { path in
                let file = Self.quote(path)
                return """
                    if [ -f \(file) ] && [ ! -L \(file) ] && encoded=$(base64 < \(file) 2>/dev/null); then
                        printf '%s' "$encoded" | tr -d '\\n'
                    else
                        printf '!'
                    fi
                    printf '\\n'
                    """
            }.joined(separator: "\n")
            let result = try await transport.run("cd \(Self.quote(remotePath)) && ( \(commands) )")
            guard result.succeeded else { throw SSHError.commandFailed(result.combined) }
            let lines = result.stdout.components(separatedBy: "\n")
            guard lines.count >= batch.count else {
                throw SSHError.transport("The SSH host returned an incomplete file read.")
            }
            for (index, path) in batch.enumerated() {
                let encoded = lines[index]
                guard let data = Data(base64Encoded: encoded), let text = String(data: data, encoding: .utf8) else {
                    results.append((path, nil))
                    continue
                }
                results.append((path, text))
            }
        }
        return results
    }

    private static func isSafeRelativePath(_ path: String) -> Bool {
        guard !path.isEmpty, !path.hasPrefix("/") else { return false }
        return path.split(separator: "/", omittingEmptySubsequences: false)
            .allSatisfy { !$0.isEmpty && $0 != "." && $0 != ".." }
    }

    /// Single-quoted shell literal. Safe for every path we allow.
    static func quote(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}

extension Array {
    func chunked(into size: Int) -> [[Element]] {
        guard size > 0 else { return [self] }
        return stride(from: 0, to: count, by: size).map {
            Array(self[$0..<Swift.min($0 + size, count)])
        }
    }
}
