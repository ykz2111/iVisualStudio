import Foundation

private struct ChangedCase {
    let name: String
    let initial: String
    let remote: String
    let base: String
    let baseSHA: String
    let remoteSHA: String
    let expectedLocal: String
    let expectedConflict: Bool
}

private enum TestFailure: Error {
    case baseFetch
}

@main
enum GitHubPullResolverTests {
    static func main() async throws {
        var assertions = 0
        let changedCases = [
            ChangedCase(
                name: "local-only",
                initial: "local edit", remote: "base", base: "base",
                baseSHA: "base-sha", remoteSHA: "base-sha",
                expectedLocal: "local edit", expectedConflict: false
            ),
            ChangedCase(
                name: "remote-only",
                initial: "base", remote: "remote edit", base: "base",
                baseSHA: "base-sha", remoteSHA: "remote-sha",
                expectedLocal: "remote edit", expectedConflict: false
            ),
            ChangedCase(
                name: "divergent",
                initial: "local edit", remote: "remote edit", base: "base",
                baseSHA: "base-sha", remoteSHA: "remote-sha",
                expectedLocal: "local edit", expectedConflict: true
            ),
            ChangedCase(
                name: "convergent",
                initial: "same edit", remote: "same edit", base: "base",
                baseSHA: "base-sha", remoteSHA: "remote-sha",
                expectedLocal: "same edit", expectedConflict: false
            ),
            ChangedCase(
                name: "unchanged",
                initial: "base", remote: "base", base: "base",
                baseSHA: "base-sha", remoteSHA: "base-sha",
                expectedLocal: "base", expectedConflict: false
            )
        ]

        for test in changedCases {
            let folder = try makeFolder()
            let file = folder.appendingPathComponent("file.txt")
            try test.initial.write(to: file, atomically: true, encoding: .utf8)
            let resolution = try await GitHubPullResolver.resolveChanged(
                localURL: file,
                remoteText: test.remote,
                remoteSHA: test.remoteSHA,
                baselineSHA: test.baseSHA,
                fetchBase: { sha in
                    precondition(sha == test.baseSHA)
                    return test.base
                }
            )
            let actual = try String(contentsOf: file, encoding: .utf8)
            precondition(actual == test.expectedLocal, "\(test.name): unexpected content \(actual)")
            precondition(resolution.conflict == test.expectedConflict, "\(test.name): unexpected conflict")
            precondition(resolution.trackedSHA == test.remoteSHA, "\(test.name): unexpected tracked baseline")
            assertions += 3
            try FileManager.default.removeItem(at: folder)
        }

        let changedFailureFolder = try makeFolder()
        let changedFailureFile = changedFailureFolder.appendingPathComponent("changed.txt")
        try "local edit".write(to: changedFailureFile, atomically: true, encoding: .utf8)
        let changedFailure = try await GitHubPullResolver.resolveChanged(
            localURL: changedFailureFile,
            remoteText: "remote edit",
            remoteSHA: "remote-sha",
            baselineSHA: "base-sha",
            fetchBase: { _ in throw TestFailure.baseFetch }
        )
        let changedFailureContent = try String(contentsOf: changedFailureFile, encoding: .utf8)
        precondition(changedFailureContent == "local edit")
        precondition(changedFailure.conflict)
        precondition(changedFailure.trackedSHA == "remote-sha")
        assertions += 3
        try FileManager.default.removeItem(at: changedFailureFolder)

        let deletionFailureFolder = try makeFolder()
        let deletionFailureFile = deletionFailureFolder.appendingPathComponent("deleted.txt")
        try "local edit".write(to: deletionFailureFile, atomically: true, encoding: .utf8)
        let deletionFailure = try await GitHubPullResolver.resolveDeletion(
            localURL: deletionFailureFile,
            baseSHA: "base-sha",
            fetchBase: { _ in throw TestFailure.baseFetch }
        )
        let deletionFailureContent = try String(contentsOf: deletionFailureFile, encoding: .utf8)
        precondition(deletionFailureContent == "local edit")
        precondition(deletionFailure.conflict)
        precondition(deletionFailure.trackedSHA == nil)
        assertions += 3
        try FileManager.default.removeItem(at: deletionFailureFolder)

        let deletionFolder = try makeFolder()
        let deletedFile = deletionFolder.appendingPathComponent("deleted.txt")
        try "base".write(to: deletedFile, atomically: true, encoding: .utf8)
        let deletion = try await GitHubPullResolver.resolveDeletion(
            localURL: deletedFile,
            baseSHA: "base-sha",
            fetchBase: { _ in "base" }
        )
        precondition(!FileManager.default.fileExists(atPath: deletedFile.path))
        precondition(!deletion.conflict)
        precondition(deletion.trackedSHA == nil)
        assertions += 3
        try FileManager.default.removeItem(at: deletionFolder)

        print("Passed \(assertions) GitHub pull regression assertions")
    }

    private static func makeFolder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }
}
