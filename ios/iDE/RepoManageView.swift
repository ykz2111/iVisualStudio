import SwiftUI

struct RepoManageView: View {
    let provider: GitProvider
    var onOpenWorkspace: (Workspace) -> Void

    @State private var searchText = ""
    @State private var selectedFilter: RepoFilter = .all
    @State private var repos: [ManagedRepo] = []
    @State private var selectedRepo: ManagedRepo?
    @State private var repoPendingDelete: ManagedRepo?
    @State private var showNewRepoSheet = false
    @State private var newRepoName = ""
    @State private var isLoading = false
    @State private var actionError: String?
    @Environment(\.dismiss) private var dismiss

    enum RepoFilter: String, CaseIterable, Identifiable {
        case all = "All"
        case `public` = "Public"
        case `private` = "Private"
        case `internal` = "Internal"

        var id: String { rawValue }
    }

    private var availableFilters: [RepoFilter] {
        provider == .gitlab ? RepoFilter.allCases : [.all, .public, .private]
    }

    private var filteredRepos: [ManagedRepo] {
        repos.filter { repo in
            let matchesSearch = searchText.isEmpty ||
                repo.name.localizedCaseInsensitiveContains(searchText) ||
                repo.owner.localizedCaseInsensitiveContains(searchText)
            let matchesFilter: Bool
            switch selectedFilter {
            case .all: matchesFilter = true
            case .public: matchesFilter = repo.visibility == .public
            case .private: matchesFilter = repo.visibility == .private
            case .internal: matchesFilter = repo.visibility == .internal
            }
            return matchesSearch && matchesFilter
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: IDETheme.minimumGap) {
                    ForEach(availableFilters) { filter in
                        Button {
                            selectedFilter = filter
                        } label: {
                            Text(filter.rawValue)
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 16)
                                .frame(minHeight: IDETheme.minimumHitTarget)
                                .foregroundStyle(selectedFilter == filter ? IDETheme.onAccent : IDETheme.secondary)
                                .background(
                                    selectedFilter == filter ? provider.accentColor : IDETheme.elevated,
                                    in: Capsule()
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, IDETheme.pageGutter)
                .padding(.vertical, 8)
            }

            List {
                if isLoading {
                    ProgressView("Loading \(provider.reposTitle.lowercased())…")
                        .listRowBackground(IDETheme.chassis)
                } else if filteredRepos.isEmpty {
                    Text("No \(provider.reposTitle.lowercased()) match your filter.")
                        .font(.subheadline)
                        .foregroundStyle(IDETheme.secondary)
                        .listRowBackground(IDETheme.chassis)
                } else {
                    ForEach(filteredRepos) { repo in
                        Button {
                            selectedRepo = repo
                        } label: {
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(repo.fullName)
                                        .font(.body.weight(.semibold))
                                        .foregroundStyle(IDETheme.primary)
                                    HStack(spacing: 8) {
                                        Text(repo.visibility.rawValue)
                                            .font(.caption2.weight(.semibold))
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(IDETheme.elevated, in: Capsule())
                                            .foregroundStyle(IDETheme.secondary)
                                        if repo.isArchived {
                                            Text("Archived")
                                                .font(.caption2.weight(.semibold))
                                                .foregroundStyle(IDETheme.amber)
                                        }
                                    }
                                }
                                Spacer()
                                Image(systemName: "ellipsis")
                                    .foregroundStyle(IDETheme.muted)
                            }
                            .frame(minHeight: IDETheme.minimumHitTarget)
                        }
                        .buttonStyle(.plain)
                        .listRowBackground(IDETheme.chassis)
                    }
                }

                if let actionError {
                    Section {
                        Text(actionError)
                            .font(.footnote)
                            .foregroundStyle(IDETheme.coral)
                            .listRowBackground(IDETheme.elevated)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .searchable(text: $searchText, prompt: "Filter \(provider.reposTitle.lowercased())")

            // Bottom thumb-bar New button (one-handed reach)
            HStack {
                Button {
                    showNewRepoSheet = true
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "plus")
                            .font(.body.weight(.semibold))
                        Text("New \(provider == .github ? "Repository" : "Project")")
                            .font(.body.weight(.semibold))
                    }
                    .frame(maxWidth: .infinity, minHeight: IDETheme.recommendedHitTarget)
                    .foregroundStyle(IDETheme.onAccent)
                    .background(provider.accentColor, in: RoundedRectangle(cornerRadius: IDETheme.cardRadius, style: .continuous))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, IDETheme.pageGutter)
            .padding(.vertical, 12)
            .background(IDETheme.thumbBar)
        }
        .background(IDETheme.canvas.ignoresSafeArea())
        .navigationTitle(provider.reposTitle)
        .navigationBarTitleDisplayMode(.inline)
        .pocketNavigationChrome()
        .task {
            await loadRepos()
        }
        .sheet(item: $selectedRepo) { repo in
            repoActionSheet(for: repo)
                .presentationDetents([.medium])
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showNewRepoSheet) {
            newRepoSheet
                .presentationDetents([.medium])
        }
        .alert("Delete \(repoPendingDelete?.name ?? "Repository")?", isPresented: Binding(
            get: { repoPendingDelete != nil },
            set: { if !$0 { repoPendingDelete = nil } }
        )) {
            Button("Delete", role: .destructive) {
                if let target = repoPendingDelete {
                    repos.removeAll { $0.id == target.id }
                    repoPendingDelete = nil
                }
            }
            Button("Cancel", role: .cancel) {
                repoPendingDelete = nil
            }
        } message: {
            Text("This action cannot be undone.")
        }
    }

    private func repoActionSheet(for repo: ManagedRepo) -> some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text(repo.fullName)
                        .font(.system(size: IDETheme.codeSize + 2, weight: .semibold, design: .monospaced))
                        .foregroundStyle(IDETheme.primary)
                    Text(repo.visibility.rawValue)
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(IDETheme.elevated, in: Capsule())
                        .foregroundStyle(IDETheme.secondary)
                }
                .listRowBackground(IDETheme.canvas)

                Button {
                    selectedRepo = nil
                    Task { await openRepo(repo) }
                } label: {
                    sheetRow(
                        title: "Open in editor",
                        subtitle: "Clone if needed and open",
                        systemImage: "chevron.left.forwardslash.chevron.right",
                        color: provider.accentColor
                    )
                }

                Button {
                    selectedRepo = nil
                } label: {
                    sheetRow(
                        title: "Edit details",
                        subtitle: "Name, description, visibility, default branch",
                        systemImage: "pencil",
                        color: IDETheme.primary
                    )
                }

                Button {
                    selectedRepo = nil
                } label: {
                    sheetRow(
                        title: "Fork",
                        subtitle: "Copy to your account or an organization",
                        systemImage: "tuningfork",
                        color: IDETheme.primary
                    )
                }

                Button {
                    if let idx = repos.firstIndex(where: { $0.id == repo.id }) {
                        repos[idx].isArchived.toggle()
                    }
                    selectedRepo = nil
                } label: {
                    sheetRow(
                        title: repo.isArchived ? "Unarchive" : "Archive",
                        subtitle: repo.isArchived ? "Restore write access" : "Make read-only",
                        systemImage: "archivebox",
                        color: IDETheme.amber
                    )
                }

                Button(role: .destructive) {
                    selectedRepo = nil
                    repoPendingDelete = repo
                } label: {
                    sheetRow(
                        title: provider == .github ? "Delete repository" : "Delete project",
                        subtitle: "Asks you to confirm first",
                        systemImage: "trash",
                        color: IDETheme.coral
                    )
                }
            }
            .listRowBackground(IDETheme.chassis)
        }
        .scrollContentBackground(.hidden)
        .background(IDETheme.canvas.ignoresSafeArea())
    }

    private func sheetRow(title: String, subtitle: String, systemImage: String, color: Color) -> some View {
        HStack(spacing: 12) {
            Image(systemName: systemImage)
                .font(.body.weight(.semibold))
                .foregroundStyle(color)
                .frame(width: 34, height: 34)
                .background(IDETheme.elevated, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(color)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(IDETheme.secondary)
            }
            Spacer()
        }
        .frame(minHeight: IDETheme.minimumHitTarget)
    }

    private var newRepoSheet: some View {
        NavigationStack {
            Form {
                Section("Name") {
                    TextField("my-project", text: $newRepoName)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .listRowBackground(IDETheme.chassis)
                }
            }
            .scrollContentBackground(.hidden)
            .background(IDETheme.canvas.ignoresSafeArea())
            .navigationTitle("New \(provider == .github ? "Repository" : "Project")")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { showNewRepoSheet = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Create") {
                        let trimmed = newRepoName.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !trimmed.isEmpty else { return }
                        repos.insert(
                            ManagedRepo(
                                id: UUID().uuidString,
                                name: trimmed,
                                owner: "you",
                                visibility: .private,
                                isArchived: false,
                                defaultBranch: "main",
                                cloneURL: "https://\(provider.rawValue).com/you/\(trimmed).git"
                            ),
                            at: 0
                        )
                        newRepoName = ""
                        showNewRepoSheet = false
                    }
                }
            }
        }
    }

    private func openRepo(_ repo: ManagedRepo) async {
        actionError = nil
        if provider == .github {
            isLoading = true
            defer { isLoading = false }
            do {
                let (binding, name) = try await WorkspaceSync.shared.cloneGitHub(
                    owner: repo.owner,
                    repo: repo.name,
                    branch: ""
                )
                let id = "github:\(binding.owner)/\(binding.repo)@\(binding.branch)"
                var library = WorkspaceLibrary.load()
                library.storeGithub(id: id, name: name, binding: binding)
                library.save()

                let workspace = Workspace(
                    id: id,
                    name: name,
                    rootURL: WorkspaceStorage.workspaceDirectory(for: id),
                    github: binding
                )
                Haptics.success()
                onOpenWorkspace(workspace)
                dismiss()
            } catch {
                actionError = error.localizedDescription
            }
        } else {
            actionError = "GitLab repository cloning uses Clone · HTTPS or GitLab Web IDE."
        }
    }

    private func loadRepos() async {
        guard repos.isEmpty else { return }
        isLoading = true
        defer { isLoading = false }

        if provider == .github,
           OAuthSessionStore.hasCredential(for: .github),
           let token = try? await OAuthSessionStore.shared.token(for: .github),
           let names = try? await GitHubClient(token: token).repositories(),
           !names.isEmpty {
            repos = names.map { full in
                let parts = full.split(separator: "/", maxSplits: 1).map(String.init)
                let owner = parts.first ?? "owner"
                let name = parts.count > 1 ? parts[1] : full
                return ManagedRepo(
                    id: full,
                    name: name,
                    owner: owner,
                    visibility: .public,
                    isArchived: false,
                    defaultBranch: "main",
                    cloneURL: "https://github.com/\(full).git"
                )
            }
        }
    }
}
