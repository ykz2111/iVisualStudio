import SwiftUI

/// S9 · Git / Diff. Changes, one tap per file to its diff, then the commit bar.
/// The bar is a 48 pt field plus the one action the screen exists for.
struct GitScreen: View {
    let workspace: Workspace
    let onBindingsChanged: (Workspace) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var changes: [PendingChange] = []
    @State private var selected: Set<String> = []
    @State private var message = ""
    @State private var isLoading = true
    @State private var isBusy = false
    @State private var banner: Banner?
    @State private var statusLine: String?
    @State private var liveGitHub: GitHubBinding?

    enum Banner {
        case error(String)
        case pushRejected(String)
        case sshPushFailed(WorkspaceSync.SSHPushFailure)
        case info(String)
    }

    private var github: GitHubBinding? { liveGitHub ?? workspace.github }
    private var ssh: SSHBinding? { workspace.ssh }

    var body: some View {
        List {
            if let banner {
                Section { bannerRow(banner) }
                    .listRowBackground(IDETheme.canvas)
                    .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
            }

            Section {
                if isLoading {
                    Text("Reading the workspace…")
                        .font(.system(size: 13))
                        .foregroundStyle(IDETheme.secondary)
                        .frame(minHeight: IDETheme.recommendedHitTarget, alignment: .leading)
                        .listRowBackground(IDETheme.chassis)
                } else if changes.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Working tree clean")
                            .font(.system(size: 15, weight: .semibold, design: .monospaced))
                            .foregroundStyle(IDETheme.primary)
                        Text(workspace.transportLabel)
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(IDETheme.secondary)
                    }
                    .frame(minHeight: IDETheme.recommendedHitTarget)
                    .listRowBackground(IDETheme.chassis)
                } else {
                    ForEach(changes) { change in
                        HStack(spacing: 4) {
                            Button {
                                toggleSelection(for: change)
                            } label: {
                                Image(systemName: selected.contains(change.path) ? "checkmark.circle.fill" : "circle")
                                    .font(.system(size: 20))
                                    .foregroundStyle(selected.contains(change.path) ? IDETheme.emerald : IDETheme.muted)
                                    .frame(width: IDETheme.minimumHitTarget, height: IDETheme.minimumHitTarget)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(selected.contains(change.path) ? "Deselect \(change.name)" : "Select \(change.name)")

                            NavigationLink {
                                DiffScreen(
                                    title: change.name,
                                    original: originalText(for: change),
                                    current: change.current,
                                    subtitle: change.path
                                )
                            } label: {
                                changeRow(change)
                            }
                            .buttonStyle(.plain)
                        }
                        .listRowBackground(IDETheme.chassis)
                        .listRowSeparatorTint(IDETheme.border)
                    }
                }
            } header: {
                HStack {
                    Text("Changes")
                    Spacer()
                    Text("\(selected.count) of \(changes.count) selected")
                        .foregroundStyle(IDETheme.secondary)
                }
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(IDETheme.primary)
                .textCase(nil)
            }

            if let statusLine {
                Section {
                    Text(statusLine)
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(IDETheme.emerald)
                        .listRowBackground(IDETheme.chassis)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(IDETheme.canvas)
        .navigationTitle("Git")
        .navigationBarTitleDisplayMode(.inline)
        .pocketNavigationChrome()
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Done") { dismiss() }
                    .frame(minHeight: IDETheme.minimumHitTarget)
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { commitBar }
        .task { await load() }
    }

    // MARK: Rows

    private func bannerRow(_ banner: Banner) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: bannerIcon(banner))
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(bannerColor(banner))
            VStack(alignment: .leading, spacing: 6) {
                Text(bannerText(banner))
                    .font(.system(size: 13, design: .monospaced))
                    .foregroundStyle(IDETheme.primary)
                    .fixedSize(horizontal: false, vertical: true)
                if case .pushRejected = banner {
                    Button {
                        Task { await pullThenPush() }
                    } label: {
                        Text("Pull, then push")
                            .font(.system(size: 13, weight: .semibold, design: .monospaced))
                            .frame(maxWidth: .infinity)
                            .frame(height: IDETheme.recommendedHitTarget)
                            .background(IDETheme.amber.opacity(0.16), in: RoundedRectangle(cornerRadius: 10))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(IDETheme.amber)
                    .disabled(isBusy)
                }
                if case .sshPushFailed(let failure) = banner {
                    Button("Retry push") {
                        Task { await retrySSHPush(failure) }
                    }
                    .frame(minHeight: IDETheme.recommendedHitTarget)
                    .disabled(isBusy)
                }
            }
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
    }

    private func changeRow(_ change: PendingChange) -> some View {
        HStack(spacing: 12) {
            Text(change.status.rawValue)
                .font(.system(size: 12, weight: .bold, design: .monospaced))
                .foregroundStyle(color(for: change.status))
                .frame(width: 20, height: 20)
                .background(color(for: change.status).opacity(0.14), in: RoundedRectangle(cornerRadius: 6))
            VStack(alignment: .leading, spacing: 2) {
                Text(change.name)
                    .font(.system(size: 14, weight: .medium, design: .monospaced))
                    .foregroundStyle(IDETheme.primary)
                    .lineLimit(1)
                if !change.directory.isEmpty {
                    Text(change.directory)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(IDETheme.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 4)
        }
        .frame(minHeight: IDETheme.recommendedHitTarget)
        .contentShape(Rectangle())
    }

    private var commitBar: some View {
        VStack(spacing: 8) {
            TextField("Commit message", text: $message, axis: .vertical)
                .lineLimit(1...3)
                .font(.system(size: 14, design: .monospaced))
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .frame(minHeight: IDETheme.recommendedHitTarget, alignment: .leading)
                .background(IDETheme.chassis, in: RoundedRectangle(cornerRadius: IDETheme.cardRadius, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: IDETheme.cardRadius, style: .continuous)
                        .strokeBorder(IDETheme.borderStrong, lineWidth: 1)
                }

            Button {
                Task { await commit() }
            } label: {
                Text(isBusy ? "Pushing…" : "Commit & push")
                    .font(.system(size: 17, weight: .semibold))
                    .frame(maxWidth: .infinity)
                    .frame(height: IDETheme.buttonHeight)
                    .background(canCommit ? IDETheme.emerald : IDETheme.elevated, in: RoundedRectangle(cornerRadius: IDETheme.cardRadius, style: .continuous))
            }
            .buttonStyle(.plain)
            .foregroundStyle(canCommit ? IDETheme.onAccent : IDETheme.muted)
            .disabled(!canCommit)
            .accessibilityHint("Commits the selected changes and pushes to the branch")
        }
        .padding(.horizontal, IDETheme.pageGutter)
        .padding(.vertical, 10)
        .background(IDETheme.thumbBar)
        .overlay(alignment: .top) {
            Rectangle().fill(IDETheme.border).frame(height: 1)
        }
    }

    // MARK: State helpers

    private var canCommit: Bool {
        if case .sshPushFailed? = banner { return false }
        return !isLoading && !isBusy && !message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !selected.isEmpty
    }

    private func toggleSelection(for change: PendingChange) {
        if selected.contains(change.path) {
            selected.remove(change.path)
        } else {
            selected.insert(change.path)
        }
    }

    private func originalText(for change: PendingChange) -> String {
        if let mirrored = change.mirrored { return mirrored }
        // GitHub base text is fetched while loading and cached here.
        return baseCache[change.path] ?? ""
    }

    @State private var baseCache: [String: String] = [:]

    private func color(for status: PendingChange.Status) -> Color {
        switch status {
        case .added: return IDETheme.emerald
        case .modified: return IDETheme.amber
        case .deleted: return IDETheme.coral
        }
    }

    private func bannerIcon(_ banner: Banner) -> String {
        switch banner {
        case .error, .pushRejected, .sshPushFailed: return "exclamationmark.triangle.fill"
        case .info: return "checkmark.circle.fill"
        }
    }

    private func bannerColor(_ banner: Banner) -> Color {
        switch banner {
        case .error: return IDETheme.coral
        case .pushRejected, .sshPushFailed: return IDETheme.amber
        case .info: return IDETheme.emerald
        }
    }

    private func bannerText(_ banner: Banner) -> String {
        switch banner {
        case .error(let text), .info(let text), .pushRejected(let text): return text
        case .sshPushFailed(let failure): return failure.localizedDescription
        }
    }

    // MARK: Actions

    private func load(showing notice: Banner? = nil) async {
        isLoading = true
        banner = notice
        changes = []
        selected = []
        baseCache = [:]
        do {
            if workspace.isGitHub, let latest = WorkspaceLibrary.load().githubBinding(id: workspace.id) {
                liveGitHub = latest
            }
            if let github {
                let pending = try await WorkspaceSync.shared.changes(binding: github)
                for change in pending where change.baseSHA != nil && change.status != .added {
                    if let base = try? await WorkspaceSync.shared.baseText(binding: github, path: change.path) {
                        baseCache[change.path] = base
                    }
                }
                changes = pending
            } else if let ssh, workspace.rootURL != nil {
                changes = try await WorkspaceSync.shared.sshGitStatus(binding: ssh, workspaceID: workspace.id)
            }
            selected = Set(changes.map(\.path))
        } catch {
            banner = .error(error.localizedDescription)
        }
        isLoading = false
    }

    private func commit() async {
        isBusy = true
        banner = nil
        statusLine = nil
        defer { isBusy = false }
        let text = message.trimmingCharacters(in: .whitespacesAndNewlines)
        let selectedPaths = changes.map(\.path).filter { selected.contains($0) }
        guard !selectedPaths.isEmpty else { return }
        do {
            if let github {
                let updated = try await WorkspaceSync.shared.commitGitHub(
                    binding: github,
                    message: text,
                    paths: selectedPaths
                )
                liveGitHub = updated
                var next = workspace
                next.github = updated
                onBindingsChanged(next)
                await storeIntoLibrary(next)
                Haptics.success()
                statusLine = "Pushed \(selectedPaths.count) change\(selectedPaths.count == 1 ? "" : "s") to \(updated.label)"
                message = ""
                await load()
            } else if let ssh {
                let output = try await WorkspaceSync.shared.sshGitCommit(
                    binding: ssh,
                    workspaceID: workspace.id,
                    message: text,
                    paths: selectedPaths
                )
                Haptics.success()
                statusLine = output.isEmpty ? "Committed on the host." : output
                message = ""
                await load()
            }
        } catch {
            Haptics.error()
            if let githubError = error as? GitHubError, case .http(let status, _) = githubError, status == 409 || status == 422 {
                banner = .pushRejected(error.localizedDescription)
            } else if let failure = error as? WorkspaceSync.SSHPushFailure {
                message = ""
                banner = .sshPushFailed(failure)
            } else {
                banner = .error(error.localizedDescription)
            }
        }
    }

    private func retrySSHPush(_ failure: WorkspaceSync.SSHPushFailure) async {
        guard let ssh else { return }
        isBusy = true
        defer { isBusy = false }
        do {
            let output = try await WorkspaceSync.shared.retrySSHPush(
                binding: ssh, workspaceID: workspace.id, failure: failure
            )
            statusLine = output.isEmpty ? "Pushed the existing host commit." : output
            Haptics.success()
            await load()
        } catch let failure as WorkspaceSync.SSHPushFailure {
            banner = .sshPushFailed(failure)
        } catch {
            banner = .error(error.localizedDescription)
            Haptics.error()
        }
    }

    private func pullThenPush() async {
        guard let github else { return }
        isBusy = true
        defer { isBusy = false }
        do {
            let (updated, conflicts) = try await WorkspaceSync.shared.pullGitHub(binding: github)
            liveGitHub = updated
            var next = workspace
            next.github = updated
            onBindingsChanged(next)
            await storeIntoLibrary(next)
            if conflicts.isEmpty {
                await load(showing: .info("Pulled. Review the changes, then commit again."))
            } else {
                await load(showing: .error("Pulled. Local edits were kept for files changed on both sides: \(conflicts.joined(separator: ", "))"))
            }
        } catch {
            Haptics.error()
            banner = .error(error.localizedDescription)
        }
    }

    private func storeIntoLibrary(_ workspace: Workspace) async {
        guard let binding = workspace.github else { return }
        var library = WorkspaceLibrary.load()
        library.storeGithub(id: workspace.id, name: workspace.name, binding: binding)
        library.save()
    }
}

/// Unified diff, two-signal per design decision 7: a glyph and a 2 pt rule, with
/// colour only as the third signal.
struct DiffScreen: View {
    let title: String
    let original: String
    let current: String
    var subtitle: String = ""

    @State private var hunks: [DiffHunk] = []
    @State private var tooLarge = false

    var body: some View {
        Group {
            if tooLarge {
                PocketEmptyStateCard(
                    title: "Too large to diff",
                    systemImage: "doc.text.magnifyingglass",
                    description: "Files over \(LineDiff.maximumLines) lines open in the editor instead."
                )
                .padding(IDETheme.pageGutter)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(IDETheme.canvas)
            } else if hunks.isEmpty {
                PocketEmptyStateCard(
                    title: "No differences",
                    systemImage: "equal.circle",
                    description: "This file matches the version it was compared against."
                )
                .padding(IDETheme.pageGutter)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(IDETheme.canvas)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(hunks) { hunk in
                            Text(hunk.header)
                                .font(.system(size: 11, weight: .medium, design: .monospaced))
                                .foregroundStyle(IDETheme.azure)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(IDETheme.chassis)

                            ForEach(hunk.lines) { line in
                                DiffLineRow(line: line)
                            }
                        }
                    }
                    .padding(.bottom, 24)
                }
            }
        }
        .background(IDETheme.editorSurface)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .pocketNavigationChrome()
        .task(id: title + current.hashValue.description) { load() }
    }

    private func load() {
        if let diff = LineDiff.between(old: original, new: current) {
            hunks = LineDiff.hunks(from: diff)
            tooLarge = false
        } else {
            hunks = []
            tooLarge = true
        }
    }
}

private struct DiffLineRow: View {
    let line: DiffLine

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            Rectangle()
                .fill(ruleColor)
                .frame(width: line.kind == .context ? 0 : 2)
            Text(line.glyph)
                .font(.system(size: 12, design: .monospaced))
                .foregroundStyle(ruleColor)
                .frame(width: 18, alignment: .center)
                .padding(.top, 3)
            Text(line.text.isEmpty ? " " : line.text)
                .font(.system(size: 13.5, design: .monospaced))
                .foregroundStyle(line.kind == .context ? IDETheme.primary : ruleColor)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 2)
                .padding(.trailing, 12)
        }
        .frame(minHeight: 20)
        .background(background)
        .accessibilityLabel("\(accessibilityPrefix)\(line.text)")
    }

    private var ruleColor: Color {
        switch line.kind {
        case .context: return IDETheme.muted
        case .added: return IDETheme.emerald
        case .removed: return IDETheme.coral
        }
    }

    private var background: Color {
        switch line.kind {
        case .context: return .clear
        case .added: return IDETheme.emerald.opacity(0.08)
        case .removed: return IDETheme.coral.opacity(0.08)
        }
    }

    private var accessibilityPrefix: String {
        switch line.kind {
        case .context: return ""
        case .added: return "Added: "
        case .removed: return "Removed: "
        }
    }
}
