import SwiftUI
import UIKit

/// Native GitHub Codespaces hub: discovery, device-flow sign-in, lifecycle
/// controls, and one-tap launch into `CodespaceWorkspaceView`.
struct CodespacesHubView: View {
    var filterRepo: String? = nil
    let onOpenCodespace: (CodespacesClient.Codespace) -> Void
    let onOpenWebIDE: (String) -> Void

    enum Filter: String, CaseIterable, Identifiable {
        case all = "All"
        case running = "Running"
        case stopped = "Stopped"

        var id: String { rawValue }
    }

    @AppStorage("ide.codespaces.clientID") private var codespacesClientID = "Ov23litUTLB4dT0LQiBE"

    @State private var isSignedIn = false
    @State private var login: String?
    @State private var codespaces: [CodespacesClient.Codespace] = []
    @State private var filter: Filter = .all
    @State private var searchText = ""
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var deviceCode: CodespacesClient.DeviceCode?
    @State private var signInTask: Task<Void, Never>?
    @State private var showNewSheet = false
    @State private var busyCodespaceNames: Set<String> = []

    private var filteredCodespaces: [CodespacesClient.Codespace] {
        codespaces.filter { cs in
            if let filterRepo, !filterRepo.isEmpty,
               cs.repoFullName?.caseInsensitiveCompare(filterRepo) != .orderedSame {
                return false
            }

            let state = cs.lifecycleState
            switch filter {
            case .all: break
            case .running:
                if !state.isRunning && !state.isTransitioning { return false }
            case .stopped:
                if !state.isStopped && !state.isFailed { return false }
            }

            let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
            if !query.isEmpty {
                let haystacks = [cs.title, cs.name, cs.repoFullName ?? "", cs.branchName ?? ""]
                if !haystacks.contains(where: { $0.localizedCaseInsensitiveContains(query) }) {
                    return false
                }
            }
            return true
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            if isSignedIn {
                filterBar
            }

            List {
                if !isSignedIn {
                    signInSection
                } else if isLoading && codespaces.isEmpty {
                    Section {
                        Text("Loading Codespaces…")
                            .font(.system(size: 13, design: .monospaced))
                            .foregroundStyle(IDETheme.secondary)
                            .frame(minHeight: IDETheme.recommendedHitTarget, alignment: .leading)
                            .listRowBackground(IDETheme.chassis)
                    }
                } else if filteredCodespaces.isEmpty {
                    Section {
                        PocketEmptyStateCard(
                            title: filterRepo.map { "No Codespaces for \($0)" } ?? "No Codespaces",
                            systemImage: "cloud",
                            description: codespaces.isEmpty
                                ? "Create a Codespace below to start coding in a cloud container."
                                : "No Codespaces match the current filter."
                        )
                        .listRowBackground(IDETheme.canvas)
                        .listRowSeparator(.hidden)
                    }
                } else {
                    Section {
                        ForEach(filteredCodespaces) { cs in
                            codespaceRow(cs)
                                .listRowBackground(IDETheme.chassis)
                                .listRowSeparatorTint(IDETheme.border)
                        }
                    } header: {
                        HStack {
                            Text(login.map { "Signed in as \($0)" } ?? "Codespaces")
                                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                                .foregroundStyle(IDETheme.secondary)
                            Spacer()
                            Text("\(filteredCodespaces.count)")
                                .font(.system(size: 12, design: .monospaced))
                                .monospacedDigit()
                                .foregroundStyle(IDETheme.secondary)
                        }
                        .textCase(nil)
                    }
                }

                if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(IDETheme.coral)
                            .listRowBackground(IDETheme.chassis)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .searchable(text: $searchText, prompt: "Filter Codespaces")
            .refreshable {
                await loadCodespaces()
            }
        }
        .background(IDETheme.canvas.ignoresSafeArea())
        .navigationTitle(filterRepo ?? "Codespaces")
        .navigationBarTitleDisplayMode(.inline)
        .pocketNavigationChrome()
        .toolbar {
            if isSignedIn {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Haptics.light()
                        Task { await loadCodespaces() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .frame(minWidth: IDETheme.minimumHitTarget, minHeight: IDETheme.minimumHitTarget)
                    }
                    .accessibilityLabel("Refresh Codespaces")
                }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            bottomBar
        }
        .sheet(isPresented: $showNewSheet) {
            NewCodespaceSheet(
                defaultRepoFullName: filterRepo,
                onCreated: { created in
                    codespaces.insert(created, at: 0)
                    onOpenCodespace(created)
                },
                onOpenWebURL: { url in
                    onOpenWebIDE(url)
                }
            )
        }
        .task {
            isSignedIn = OAuthSessionStore.hasCredential(for: .codespaces)
            if isSignedIn {
                await loadCodespaces()
            }
        }
        .onDisappear {
            signInTask?.cancel()
            OAuthWebSignIn.cancelCurrent()
        }
    }

    // MARK: - Filter Bar

    private var filterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: IDETheme.minimumGap) {
                ForEach(Filter.allCases) { item in
                    Button {
                        Haptics.light()
                        filter = item
                    } label: {
                        Text(item.rawValue)
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 16)
                            .frame(minHeight: IDETheme.minimumHitTarget)
                            .foregroundStyle(filter == item ? IDETheme.onAccent : IDETheme.secondary)
                            .background(
                                filter == item ? IDETheme.azure : IDETheme.elevated,
                                in: Capsule()
                            )
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(filter == item ? .isSelected : [])
                }
            }
            .padding(.horizontal, IDETheme.pageGutter)
            .padding(.vertical, 8)
        }
        .background(IDETheme.canvas)
    }

    // MARK: - Sign-In Section

    private var signInSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    PocketIconTile(systemImage: "cloud.fill", color: IDETheme.azure)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("GitHub Codespaces")
                            .font(.headline)
                            .foregroundStyle(IDETheme.primary)
                        Text("Sign in with GitHub device flow to list, start, stop, and inspect your cloud containers.")
                            .font(.caption)
                            .foregroundStyle(IDETheme.secondary)
                    }
                }

                TextField("GitHub OAuth App client ID", text: $codespacesClientID)
                    .font(.system(size: 13, design: .monospaced))
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .padding(.horizontal, 12)
                    .frame(height: IDETheme.minimumHitTarget)
                    .background(IDETheme.elevated, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .foregroundStyle(IDETheme.primary)

                if let deviceCode {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("One-time code copied: \(deviceCode.userCode)")
                            .font(.system(size: 14, weight: .semibold, design: .monospaced))
                            .foregroundStyle(IDETheme.azure)
                        Text("Approve in the browser sheet to finish signing in.")
                            .font(.caption)
                            .foregroundStyle(IDETheme.secondary)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(IDETheme.elevated, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }

                Button {
                    if signInTask != nil {
                        signInTask?.cancel()
                        OAuthWebSignIn.cancelCurrent()
                    } else {
                        startSignIn()
                    }
                } label: {
                    Text(signInTask == nil ? "Sign in to Codespaces" : "Cancel sign-in")
                        .font(.system(size: 16, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .frame(height: IDETheme.recommendedHitTarget)
                        .background(
                            signInTask == nil ? IDETheme.emerald : IDETheme.elevated,
                            in: RoundedRectangle(cornerRadius: IDETheme.cardRadius, style: .continuous)
                        )
                }
                .buttonStyle(.plain)
                .foregroundStyle(signInTask == nil ? IDETheme.onAccent : IDETheme.primary)
                .disabled(codespacesClientID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .padding(.vertical, 8)
            .listRowBackground(IDETheme.chassis)
        }
    }

    // MARK: - Codespace Row

    private func codespaceRow(_ cs: CodespacesClient.Codespace) -> some View {
        let state = cs.lifecycleState
        let color = color(for: state)
        let isBusy = busyCodespaceNames.contains(cs.name)

        return Button {
            Haptics.light()
            onOpenCodespace(cs)
        } label: {
            HStack(spacing: 12) {
                PocketIconTile(systemImage: state.symbolName, color: color)

                VStack(alignment: .leading, spacing: 3) {
                    Text(cs.repoFullName ?? cs.title)
                        .font(.system(size: 15, weight: .semibold, design: .monospaced))
                        .foregroundStyle(IDETheme.primary)
                        .lineLimit(1)

                    HStack(spacing: 4) {
                        if let branch = cs.branchName {
                            Text(branch)
                                .lineLimit(1)
                        } else {
                            Text(cs.name)
                                .lineLimit(1)
                        }
                        if let machine = cs.machineSummary {
                            Text("·")
                                .foregroundStyle(IDETheme.muted)
                            Text(machine)
                                .lineLimit(1)
                        }
                    }
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(IDETheme.secondary)
                }

                Spacer(minLength: 8)

                HStack(spacing: 4) {
                    Image(systemName: state.symbolName)
                        .font(.system(size: 10, weight: .semibold))
                    Text(isBusy ? "Updating" : state.displayLabel)
                        .font(.system(size: 11, weight: .semibold))
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .foregroundStyle(color)
                .background(color.opacity(0.14), in: Capsule())
            }
            .frame(minHeight: IDETheme.rowHeight - 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(cs.repoFullName ?? cs.title), \(cs.branchName ?? ""), \(state.displayLabel)")
        .contextMenu {
            if state.isStopped || state.isFailed {
                Button("Start Codespace", systemImage: "play.fill") {
                    Task { await toggleCodespace(cs, start: true) }
                }
            } else if state.isRunning {
                Button("Stop Codespace", systemImage: "stop.circle", role: .destructive) {
                    Task { await toggleCodespace(cs, start: false) }
                }
            }
            if let url = cs.editorURL {
                Button("Open in Browser IDE", systemImage: "globe") {
                    onOpenWebIDE(url.absoluteString)
                }
            }
        }
    }

    private func color(for state: CodespaceLifecycleState) -> Color {
        if state.isRunning { return IDETheme.emerald }
        if state.isTransitioning { return IDETheme.azure }
        if state.isFailed { return IDETheme.coral }
        return IDETheme.amber
    }

    // MARK: - Bottom Thumb-Arc Bar

    private var bottomBar: some View {
        HStack(spacing: IDETheme.minimumGap) {
            Button {
                Haptics.light()
                onOpenWebIDE("https://github.com/codespaces")
            } label: {
                Label("Browser", systemImage: "globe")
                    .font(.system(size: 15, weight: .semibold))
                    .padding(.horizontal, 16)
                    .frame(height: IDETheme.recommendedHitTarget)
                    .background(IDETheme.elevated, in: RoundedRectangle(cornerRadius: IDETheme.cardRadius, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: IDETheme.cardRadius, style: .continuous)
                            .stroke(IDETheme.borderStrong, lineWidth: 1)
                    )
            }
            .buttonStyle(.plain)
            .foregroundStyle(IDETheme.primary)

            Button {
                Haptics.medium()
                if isSignedIn {
                    showNewSheet = true
                } else {
                    startSignIn()
                }
            } label: {
                Label(isSignedIn ? "New Codespace" : "Sign In", systemImage: isSignedIn ? "plus" : "person.badge.key")
                    .font(.system(size: 16, weight: .semibold))
                    .frame(maxWidth: .infinity)
                    .frame(height: IDETheme.recommendedHitTarget)
                    .background(IDETheme.emerald, in: RoundedRectangle(cornerRadius: IDETheme.cardRadius, style: .continuous))
            }
            .buttonStyle(.plain)
            .foregroundStyle(IDETheme.onAccent)
        }
        .padding(.horizontal, IDETheme.pageGutter)
        .padding(.vertical, 10)
        .background(IDETheme.thumbBar)
        .overlay(alignment: .top) {
            Rectangle().fill(IDETheme.border).frame(height: 1)
        }
    }

    // MARK: - Networking

    private func loadCodespaces() async {
        guard !isLoading else { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            let token = try await OAuthSessionStore.shared.token(for: .codespaces)
            let client = CodespacesClient()
            async let userLogin = client.login(token: token)
            async let list = client.list(token: token)
            login = try await userLogin
            codespaces = try await list
        } catch {
            if let failure = error as? CodespacesClient.Failure, case .unauthorized = failure {
                await OAuthSessionStore.shared.signOut(.codespaces)
                isSignedIn = false
                login = nil
                codespaces = []
            }
            errorMessage = error.localizedDescription
        }
    }

    private func toggleCodespace(_ cs: CodespacesClient.Codespace, start: Bool) async {
        guard !busyCodespaceNames.contains(cs.name) else { return }
        busyCodespaceNames.insert(cs.name)
        defer { busyCodespaceNames.remove(cs.name) }
        do {
            let token = try await OAuthSessionStore.shared.token(for: .codespaces)
            let client = CodespacesClient()
            let updated = start
                ? try await client.start(name: cs.name, token: token)
                : try await client.stop(name: cs.name, token: token)
            if let idx = codespaces.firstIndex(where: { $0.id == cs.id }) {
                codespaces[idx] = updated
            }
            Haptics.success()
        } catch {
            errorMessage = error.localizedDescription
            Haptics.error()
        }
    }

    private func startSignIn() {
        errorMessage = nil
        let clientID = codespacesClientID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clientID.isEmpty else {
            errorMessage = "Enter a GitHub OAuth App client ID."
            return
        }
        signInTask = Task {
            defer {
                signInTask = nil
                deviceCode = nil
            }
            let client = CodespacesClient()
            do {
                let code = try await client.beginSignIn(clientID: clientID, scope: CodespacesClient.codespacesScope)
                try Task.checkCancellation()
                deviceCode = code
                UIPasteboard.general.string = code.userCode
                Task { try? await OAuthWebSignIn.open(code.verificationUri) }
                let credential = try await client.accessToken(clientID: clientID, code: code)
                OAuthWebSignIn.cancelCurrent()
                try await OAuthSessionStore.shared.save(credential, for: .codespaces)
                isSignedIn = true
                Haptics.success()
                await loadCodespaces()
            } catch is CancellationError {
                return
            } catch {
                errorMessage = error.localizedDescription
                Haptics.error()
            }
        }
    }
}

// MARK: - New Codespace Sheet

private struct NewCodespaceSheet: View {
    var defaultRepoFullName: String?
    let onCreated: (CodespacesClient.Codespace) -> Void
    let onOpenWebURL: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var repoInput = ""
    @State private var branchInput = ""
    @State private var repositories: [String] = []
    @State private var machines: [CodespacesClient.Codespace.Machine] = []
    @State private var selectedMachine: String = ""
    @State private var isLoadingMachines = false
    @State private var isCreating = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("Repository") {
                    TextField("owner/repository", text: $repoInput)
                        .font(.system(size: 14, design: .monospaced))
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .listRowBackground(IDETheme.chassis)

                    if !repositories.isEmpty {
                        Menu {
                            ForEach(repositories, id: \.self) { name in
                                Button(name) {
                                    repoInput = name
                                    Task { await loadMachines() }
                                }
                            }
                        } label: {
                            Label("Choose from \(repositories.count) repositories", systemImage: "list.bullet")
                                .font(.system(size: 13, design: .monospaced))
                                .foregroundStyle(IDETheme.azure)
                                .frame(minHeight: IDETheme.minimumHitTarget)
                        }
                        .listRowBackground(IDETheme.chassis)
                    }

                    TextField("Branch (optional, default branch)", text: $branchInput)
                        .font(.system(size: 14, design: .monospaced))
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .listRowBackground(IDETheme.chassis)
                }

                if !machines.isEmpty {
                    Section("Machine") {
                        Picker("Machine type", selection: $selectedMachine) {
                            ForEach(machines) { machine in
                                Text(machine.specSummary ?? machine.name)
                                    .tag(machine.name)
                            }
                        }
                        .listRowBackground(IDETheme.chassis)
                    }
                } else if isLoadingMachines {
                    Section {
                        Text("Checking available machines…")
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(IDETheme.secondary)
                            .listRowBackground(IDETheme.chassis)
                    }
                }

                if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(IDETheme.coral)
                            .listRowBackground(IDETheme.chassis)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(IDETheme.canvas)
            .navigationTitle("New Codespace")
            .navigationBarTitleDisplayMode(.inline)
            .pocketNavigationChrome()
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }
                        .frame(minHeight: IDETheme.minimumHitTarget)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    if let parsed = CodespaceFormatting.ownerAndRepo(from: repoInput),
                       let webURL = WebIDEURLBuilder.codespaces(
                           owner: parsed.owner,
                           repo: parsed.repo,
                           branch: branchInput.trimmingCharacters(in: .whitespacesAndNewlines)
                       ) {
                        Button("Web") {
                            dismiss()
                            onOpenWebURL(webURL.absoluteString)
                        }
                        .frame(minHeight: IDETheme.minimumHitTarget)
                    }
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                VStack(spacing: 0) {
                    Button {
                        Haptics.medium()
                        Task { await createCodespace() }
                    } label: {
                        Text(isCreating ? "Creating Codespace…" : "Create Codespace")
                            .font(.system(size: 16, weight: .semibold))
                            .frame(maxWidth: .infinity)
                            .frame(height: IDETheme.recommendedHitTarget)
                            .background(
                                canCreate ? IDETheme.emerald : IDETheme.elevated,
                                in: RoundedRectangle(cornerRadius: IDETheme.cardRadius, style: .continuous)
                            )
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(canCreate ? IDETheme.onAccent : IDETheme.muted)
                    .disabled(!canCreate || isCreating)
                }
                .padding(.horizontal, IDETheme.pageGutter)
                .padding(.vertical, 12)
                .background(IDETheme.thumbBar)
                .overlay(alignment: .top) {
                    Rectangle().fill(IDETheme.border).frame(height: 1)
                }
            }
            .task {
                if let defaultRepoFullName, !defaultRepoFullName.isEmpty {
                    repoInput = defaultRepoFullName
                    await loadMachines()
                }
                if OAuthSessionStore.hasCredential(for: .github),
                   let token = try? await OAuthSessionStore.shared.token(for: .github) {
                    repositories = (try? await GitHubClient(token: token).repositories()) ?? []
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private var canCreate: Bool {
        CodespaceFormatting.ownerAndRepo(from: repoInput) != nil
    }

    private func loadMachines() async {
        guard let parsed = CodespaceFormatting.ownerAndRepo(from: repoInput),
              OAuthSessionStore.hasCredential(for: .codespaces) else { return }
        isLoadingMachines = true
        defer { isLoadingMachines = false }
        if let token = try? await OAuthSessionStore.shared.token(for: .codespaces),
           let loaded = try? await CodespacesClient().machines(owner: parsed.owner, repo: parsed.repo, token: token) {
            machines = loaded
            if selectedMachine.isEmpty, let first = loaded.first {
                selectedMachine = first.name
            }
        }
    }

    private func createCodespace() async {
        guard let parsed = CodespaceFormatting.ownerAndRepo(from: repoInput) else { return }
        isCreating = true
        errorMessage = nil
        defer { isCreating = false }
        do {
            let token = try await OAuthSessionStore.shared.token(for: .codespaces)
            let created = try await CodespacesClient().create(
                owner: parsed.owner,
                repo: parsed.repo,
                ref: branchInput,
                machine: selectedMachine.isEmpty ? nil : selectedMachine,
                token: token
            )
            Haptics.success()
            dismiss()
            onCreated(created)
        } catch {
            errorMessage = error.localizedDescription
            Haptics.error()
        }
    }
}
