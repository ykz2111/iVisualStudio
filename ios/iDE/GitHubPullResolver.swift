import Foundation

struct GitHubPullResolution {
    let conflict: Bool
    let trackedSHA: String?
}

enum GitHubPullResolver {
    static func resolveChanged(
        localURL: URL,
        remoteText: String,
        remoteSHA: String,
        baselineSHA: String?,
        fetchBase: (String) async throws -> String
    ) async throws -> GitHubPullResolution {
        guard FileManager.default.fileExists(atPath: localURL.path) else {
            try write(remoteText, to: localURL)
            return GitHubPullResolution(conflict: false, trackedSHA: remoteSHA)
        }
        guard let local = try? String(contentsOf: localURL, encoding: .utf8) else {
            return GitHubPullResolution(conflict: true, trackedSHA: remoteSHA)
        }
        guard local != remoteText else {
            return GitHubPullResolution(conflict: false, trackedSHA: remoteSHA)
        }
        guard let baselineSHA, let base = try? await fetchBase(baselineSHA) else {
            return GitHubPullResolution(conflict: true, trackedSHA: remoteSHA)
        }

        let localChanged = local != base
        let remoteChanged = remoteText != base
        if localChanged {
            // Both changed: conflict and keep local. Local-only: keep local without conflict.
            return GitHubPullResolution(conflict: remoteChanged, trackedSHA: remoteSHA)
        }
        if remoteChanged {
            try write(remoteText, to: localURL)
        }
        // Remote-only writes remote; neither leaves the unchanged file alone.
        return GitHubPullResolution(conflict: false, trackedSHA: remoteSHA)
    }

    static func resolveDeletion(
        localURL: URL,
        baseSHA: String,
        fetchBase: (String) async throws -> String
    ) async throws -> GitHubPullResolution {
        guard FileManager.default.fileExists(atPath: localURL.path) else {
            return GitHubPullResolution(conflict: false, trackedSHA: nil)
        }
        guard let local = try? String(contentsOf: localURL, encoding: .utf8),
              let base = try? await fetchBase(baseSHA) else {
            return GitHubPullResolution(conflict: true, trackedSHA: nil)
        }
        guard local == base else {
            return GitHubPullResolution(conflict: true, trackedSHA: nil)
        }
        try FileManager.default.removeItem(at: localURL)
        return GitHubPullResolution(conflict: false, trackedSHA: nil)
    }

    private static func write(_ text: String, to url: URL) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try text.write(to: url, atomically: true, encoding: .utf8)
    }
}
