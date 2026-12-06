import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var navigationPath: [NavigationRoute] = []
    @State private var library = WorkspaceLibrary.load()
    @State private var showFolderImporter = false
    @State private var showConnections = false
    @State private var showSettings = false
    @State private var quickOpenWorkspace: Workspace?
    @State private var importError: String?
    @State private var activeFolderAccess: [String: URL] = [:]
    @State private var showArchivedWorkspaces = false
    @State private var showShareInbox = false
    @State private var shareInboxItems: [ShareInbox.Item] = []
    @State private var hasCodespacesCredential = OAuthSessionStore.hasCredential(for: .codespaces)
    @AppStorage("ide.advanced.webview") private var advancedWeb = false
    @AppStorage("ide.advanced.webURL") private var advancedWebURL = ""

    private var workspaces: [Workspace] {
        [.sample] + library.workspaces().filter { !library.isArchived(id: $0.id) }
    }

    private var archivedWorkspaces: [Workspace] {
        library.workspaces().filter { library.isArchived(id: $0.id) }
    }

    /// The webview workspace exists only when Settings enables it, and it is
    /// never the default surface (build plan §5).
    private var webURL: String? {
        let trimmed = advancedWebURL.trimmingCharacters(in: .whitespaces)
        guard advancedWeb, !trimmed.isEmpty else { return nil }
        let normalized = trimmed.contains("://") ? trimmed : "https://" + trimmed
        guard let components = URLComponents(string: normalized),
              components.scheme?.lowercased() == "https",
              components.host != nil,
              components.user == nil,
              components.password == nil else { return nil }
        return normalized
    }

    var body: some View {
        NavigationStack(path: $navigationPath) {
            HomeScreen(
                workspaces: workspaces,
                webURL: webURL,
                showCodespacesRow: hasCodespacesCredential,
                onOpenFolder: { showFolderImporter = true },
                onConnect: { showConnections = true },
                onSettings: { showSettings = true },
                onOpenCodespaces: { navigationPath.append(.codespacesHub(filterRepo: nil)) },
                onShowArchive: archivedWorkspaces.isEmpty ? nil : { showArchivedWorkspaces = true },
                onShowInbox: shareInboxItems.isEmpty ? nil : { showShareInbox = true },
                onRemove: remove
            )
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: NavigationRoute.self) { route in
                switch route {
                case .workspace(let workspace):
                    WorkspaceBrowserView(
                        workspace: workspace,
                        onQuickOpen: { quickOpenWorkspace = workspace },
                        onOpenWebIDE: { navigationPath.append(.web($0)) },
                        onOpenCodespacesHub: { navigationPath.append(.codespacesHub(filterRepo: $0)) },
                        onOpenDefinition: openDefinition
                    )
                case .directory(let workspace, let path):
                    WorkspaceBrowserView(
                        workspace: workspace,
                        directoryPath: path,
                        onQuickOpen: { quickOpenWorkspace = workspace },
                        onOpenWebIDE: { navigationPath.append(.web($0)) },
                        onOpenCodespacesHub: { navigationPath.append(.codespacesHub(filterRepo: $0)) },
                        onOpenDefinition: openDefinition
                    )
                case .file(let file):
                    EditorScreenView(file: file, onOpenDefinition: openDefinition)
                case .definition(let file, let line, let column):
                    EditorScreenView(file: file, initialPosition: (line, column), onOpenDefinition: openDefinition)
                case .web(let url):
                    WebWorkspaceView(urlString: url)
                case .codespacesHub(let filterRepo):
                    CodespacesHubView(
                        filterRepo: filterRepo,
                        onOpenCodespace: { codespace in
                            navigationPath.append(.codespace(codespace.routePayload))
                        },
                        onOpenWebIDE: { url in
                            navigationPath.append(.web(url))
                        }
                    )
                case .codespace(let payload):
                    CodespaceWorkspaceView(
                        initialCodespace: CodespacesClient.Codespace(from: payload),
                        onOpenWebIDE: { url in
                            navigationPath.append(.web(url))
                        }
                    )
                }
            }
        }
        .tint(IDETheme.azure)
        .background(IDETheme.canvas.ignoresSafeArea())
        .fileImporter(
            isPresented: $showFolderImporter,
            allowedContentTypes: [.folder],
            allowsMultipleSelection: false,
            onCompletion: handleFolderImport
        )
        .sheet(item: $quickOpenWorkspace) { workspace in
            QuickOpenSheet(workspace: workspace) { file in
                quickOpenWorkspace = nil
                navigationPath.append(.file(file))
            }
        }
        .sheet(isPresented: $showConnections) {
            WelcomeView(
                onOpenWorkspace: { workspace in
                    library = WorkspaceLibrary.load()
                    if library.isArchived(id: workspace.id) {
                        restore(workspace)
                    }
                    showConnections = false
                    navigationPath.append(.workspace(workspace))
                },
                onOpenWebIDE: { url in
                    showConnections = false
                    navigationPath.append(.web(url))
                },
                onOpenCodespace: { codespace in
                    showConnections = false
                    navigationPath.append(.codespace(codespace.routePayload))
                }
            )
        }
        .sheet(isPresented: $showSettings) {
            NavigationStack {
                SettingsScreen()
            }
        }
        .sheet(isPresented: $showArchivedWorkspaces) {
            NavigationStack {
                List(archivedWorkspaces) { workspace in
                Button {
                    restore(workspace)
                    showArchivedWorkspaces = false
                } label: {
                    Label(workspace.name, systemImage: "arrow.uturn.backward")
                        .foregroundStyle(IDETheme.primary)
                        .frame(minHeight: IDETheme.minimumHitTarget)
                }
                .listRowBackground(IDETheme.chassis)
                .accessibilityHint("Restore this workspace to the list")
                }
                .scrollContentBackground(.hidden)
                .background(IDETheme.canvas)
                .navigationTitle("Archived Workspaces")
                .navigationBarTitleDisplayMode(.inline)
                .pocketNavigationChrome()
                .toolbar {
                    Button("Done") { showArchivedWorkspaces = false }
                }
            }
        }
        .sheet(isPresented: $showShareInbox) { shareInbox }
        .task {
            for workspace in library.workspaces() where !workspace.isGitHub && !workspace.isSSH {
                guard activeFolderAccess[workspace.id] == nil,
                      let url = workspace.rootURL, url.startAccessingSecurityScopedResource() else { continue }
                activeFolderAccess[workspace.id] = url
            }
            refreshShareInbox()
        }
        .onDisappear {
            for url in activeFolderAccess.values { url.stopAccessingSecurityScopedResource() }
            activeFolderAccess.removeAll()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                refreshShareInbox()
                hasCodespacesCredential = OAuthSessionStore.hasCredential(for: .codespaces)
            }
        }
        .onChange(of: showConnections) { _, _ in
            hasCodespacesCredential = OAuthSessionStore.hasCredential(for: .codespaces)
        }
        .onChange(of: showSettings) { _, _ in
            hasCodespacesCredential = OAuthSessionStore.hasCredential(for: .codespaces)
        }
        .onChange(of: navigationPath) { _, _ in
            hasCodespacesCredential = OAuthSessionStore.hasCredential(for: .codespaces)
        }
        .alert("Couldn't open folder", isPresented: Binding(
            get: { importError != nil },
            set: { if !$0 { importError = nil } }
        )) {
            Button("OK", role: .cancel) { importError = nil }
        } message: {
            Text(importError ?? "Please choose a folder that the Files app can access.")
        }
    }

    private var shareInbox: some View {
        NavigationStack {
            List(shareInboxItems) { item in
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.fileName)
                        .font(.headline)
                    let destinations = workspaces.filter { $0.rootURL != nil }
                    if destinations.isEmpty {
                        Text("Open a folder or connect a workspace to import this file.")
                            .font(.footnote)
                            .foregroundStyle(IDETheme.secondary)
                    } else {
                        Menu("Import into workspace", systemImage: "square.and.arrow.down") {
                            ForEach(destinations) { workspace in
                                Button(workspace.name) { importSharedFile(item, into: workspace) }
                            }
                        }
                        .frame(minHeight: IDETheme.minimumHitTarget)
                    }
                }
                .listRowBackground(IDETheme.chassis)
                .listRowSeparatorTint(IDETheme.border)
                .swipeActions {
                    Button("Discard", systemImage: "trash", role: .destructive) {
                        discardSharedFile(item)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(IDETheme.canvas)
            .overlay {
                if shareInboxItems.isEmpty {
                    PocketEmptyStateCard(
                        title: "No shared files",
                        systemImage: "tray",
                        description: "Files sent from the share sheet will appear here."
                    )
                    .padding(.horizontal, IDETheme.pageGutter)
                }
            }
            .navigationTitle("Shared Files")
            .navigationBarTitleDisplayMode(.inline)
            .pocketNavigationChrome()
            .toolbar { Button("Done") { showShareInbox = false } }
        }
        .alert("Couldn't process shared file", isPresented: Binding(
            get: { shareInboxError != nil },
            set: { if !$0 { shareInboxError = nil } }
        )) {
            Button("OK", role: .cancel) { shareInboxError = nil }
        } message: {
            Text(shareInboxError ?? "")
        }
    }

    @State private var shareInboxError: String?

    private func refreshShareInbox() {
        shareInboxItems = (try? ShareInbox.items()) ?? []
    }

    private func importSharedFile(_ item: ShareInbox.Item, into workspace: Workspace) {
        guard let directory = workspace.rootURL else { return }
        do {
            _ = try ShareInbox.write(item, into: directory)
        } catch {
            shareInboxError = error.localizedDescription
            return
        }
        do {
            try ShareInbox.remove(item)
            refreshShareInbox()
            Haptics.success()
        } catch {
            shareInboxError = "The file was imported, but its inbox copy could not be removed. \(error.localizedDescription)"
        }
    }

    private func discardSharedFile(_ item: ShareInbox.Item) {
        do {
            try ShareInbox.remove(item)
            refreshShareInbox()
        } catch {
            shareInboxError = error.localizedDescription
        }
    }

    private func handleFolderImport(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }
            let id = "local:" + url.standardizedFileURL.path
            let needsAccess = activeFolderAccess[id] == nil
            guard !needsAccess || url.startAccessingSecurityScopedResource() else {
                importError = "iOS did not grant access to that folder. Try one from On My iPhone or iCloud Drive."
                return
            }
            do {
                var updated = WorkspaceLibrary.load()
                try updated.upsert(local: url, name: url.lastPathComponent)
                try updated.persist()
                library = updated
                if needsAccess { activeFolderAccess[id] = url }
                Haptics.success()
            } catch {
                if needsAccess { url.stopAccessingSecurityScopedResource() }
                importError = error.localizedDescription
            }
        case .failure(let error):
            importError = error.localizedDescription
        }
    }

    private func remove(_ workspace: Workspace) {
        library = WorkspaceLibrary.load()
        if workspace.isGitHub || workspace.isSSH {
            library.archiveRemote(id: workspace.id)
            if workspace.isSSH {
                Task { await WorkspaceSync.shared.disconnectSSH(workspaceID: workspace.id) }
            }
        } else {
            library.remove(id: workspace.id)
            activeFolderAccess.removeValue(forKey: workspace.id)?.stopAccessingSecurityScopedResource()
        }
        library.save()
        Haptics.medium()
    }

    private func restore(_ workspace: Workspace) {
        library = WorkspaceLibrary.load()
        library.restoreRemote(id: workspace.id)
        library.save()
    }

    private func openDefinition(_ file: CodeFile, line: Int, column: Int) {
        navigationPath.append(.definition(file, line: line, column: column))
    }
}

private struct HomeScreen: View {
    let workspaces: [Workspace]
    let webURL: String?
    let showCodespacesRow: Bool
    let onOpenFolder: () -> Void
    let onConnect: () -> Void
    let onSettings: () -> Void
    let onOpenCodespaces: () -> Void
    let onShowArchive: (() -> Void)?
    let onShowInbox: (() -> Void)?
    let onRemove: (Workspace) -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .center, spacing: 12) {
                    ZStack {
                        RoundedRectangle(cornerRadius: IDETheme.iconTileRadius, style: .continuous)
                            .fill(IDETheme.azure)
                            .frame(width: IDETheme.iconTileSize, height: IDETheme.iconTileSize)
                        Image(systemName: "chevron.left.forwardslash.chevron.right")
                            .font(.system(size: 18, weight: .bold, design: .monospaced))
                            .foregroundStyle(IDETheme.onAccent)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Pocket Code")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(IDETheme.secondary)
                        Text("Workspaces")
                            .font(.system(size: 30, weight: .bold, design: .rounded))
                            .foregroundStyle(IDETheme.primary)
                    }
                    Spacer()
                    Button(action: onSettings) {
                        Image(systemName: "gearshape")
                            .font(.system(size: 17, weight: .medium))
                            .frame(width: IDETheme.minimumHitTarget, height: IDETheme.minimumHitTarget)
                            .background(IDETheme.chassis, in: Circle())
                            .overlay(Circle().stroke(IDETheme.border, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(IDETheme.primary)
                    .accessibilityLabel("Settings")
                }
                .padding(.top, 12)
                .padding(.bottom, 16)

                VStack(spacing: 0) {
                    ForEach(Array(workspaces.enumerated()), id: \.element.id) { index, workspace in
                        if index > 0 {
                            rowDivider
                        }
                        NavigationLink(value: NavigationRoute.workspace(workspace)) {
                            WorkspaceRow(workspace: workspace)
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            if !workspace.isSample {
                                Button(
                                    workspace.isGitHub || workspace.isSSH ? "Archive workspace" : "Remove from list",
                                    systemImage: workspace.isGitHub || workspace.isSSH ? "archivebox" : "trash"
                                ) {
                                    onRemove(workspace)
                                }
                            }
                        }
                    }
                }
                .pocketCard(radius: IDETheme.groupRadius)

                if showCodespacesRow || onShowArchive != nil || onShowInbox != nil || webURL != nil {
                    Text("OTHER")
                        .font(.caption.weight(.semibold))
                        .tracking(0.8)
                        .foregroundStyle(IDETheme.secondary)
                        .padding(.top, 22)
                        .padding(.bottom, 8)
                        .padding(.leading, 4)

                    VStack(spacing: 0) {
                        if showCodespacesRow {
                            Button(action: onOpenCodespaces) {
                                HStack(spacing: 14) {
                                    PocketIconTile(systemImage: "cloud.fill", color: IDETheme.azure)
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text("GitHub Codespaces")
                                            .font(.body.weight(.semibold))
                                            .foregroundStyle(IDETheme.primary)
                                        Text("Cloud containers · native & Web IDE")
                                            .font(.system(size: 12, design: .monospaced))
                                            .foregroundStyle(IDETheme.secondary)
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(IDETheme.muted)
                                }
                                .padding(.horizontal, 16)
                                .frame(minHeight: IDETheme.rowHeight)
                            }
                            .buttonStyle(.plain)
                        }

                        if let onShowArchive {
                            if showCodespacesRow { rowDivider }
                            Button(action: onShowArchive) {
                                HStack(spacing: 14) {
                                    PocketIconTile(systemImage: "archivebox", color: IDETheme.secondary)
                                    Text("Archived workspaces")
                                        .font(.body.weight(.semibold))
                                        .foregroundStyle(IDETheme.primary)
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(IDETheme.muted)
                                }
                                .padding(.horizontal, 16)
                                .frame(minHeight: IDETheme.rowHeight)
                            }
                            .buttonStyle(.plain)
                        }

                        if let onShowInbox {
                            if showCodespacesRow || onShowArchive != nil { rowDivider }
                            Button(action: onShowInbox) {
                                HStack(spacing: 14) {
                                    PocketIconTile(systemImage: "tray", color: IDETheme.azure)
                                    Text("Shared files")
                                        .font(.body.weight(.semibold))
                                        .foregroundStyle(IDETheme.primary)
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(IDETheme.muted)
                                }
                                .padding(.horizontal, 16)
                                .frame(minHeight: IDETheme.rowHeight)
                            }
                            .buttonStyle(.plain)
                        }

                        if let webURL {
                            if showCodespacesRow || onShowArchive != nil || onShowInbox != nil { rowDivider }
                            NavigationLink(value: NavigationRoute.web(webURL)) {
                                RecentFileRow(
                                    icon: "globe",
                                    title: URL(string: webURL)?.host ?? "Web workspace",
                                    subtitle: "Remote editor · WebKit",
                                    accent: IDETheme.azure
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .pocketCard(radius: IDETheme.groupRadius)
                }
            }
            .padding(.horizontal, IDETheme.pageGutter)
            .padding(.bottom, 20)
        }
        .background(IDETheme.canvas)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            HStack(spacing: IDETheme.minimumGap) {
                bottomButton("Open folder", systemImage: "folder.badge.plus", isPrimary: false, action: onOpenFolder)
                bottomButton("Connect", systemImage: "plus", isPrimary: true, action: onConnect)
            }
            .padding(.horizontal, IDETheme.pageGutter)
            .padding(.vertical, 10)
            .background(IDETheme.thumbBar)
            .overlay(alignment: .top) {
                Rectangle().fill(IDETheme.border).frame(height: 1)
            }
        }
    }

    private var rowDivider: some View {
        Rectangle()
            .fill(IDETheme.border)
            .frame(height: 1)
    }

    private func bottomButton(
        _ title: String,
        systemImage: String,
        isPrimary: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            Haptics.light()
            action()
        } label: {
            Label(title, systemImage: systemImage)
                .font(.system(size: 16, weight: .semibold))
                .lineLimit(1)
                .frame(maxWidth: .infinity)
                .frame(height: IDETheme.buttonHeight)
                .background(
                    isPrimary ? IDETheme.azure : IDETheme.elevated,
                    in: RoundedRectangle(cornerRadius: IDETheme.cardRadius, style: .continuous)
                )
                .overlay {
                    if !isPrimary {
                        RoundedRectangle(cornerRadius: IDETheme.cardRadius, style: .continuous)
                            .strokeBorder(IDETheme.borderStrong, lineWidth: 1)
                    }
                }
        }
        .buttonStyle(.plain)
        .foregroundStyle(isPrimary ? IDETheme.onAccent : IDETheme.primary)
    }
}

private struct WorkspaceRow: View {
    let workspace: Workspace

    private var glyph: String {
        if workspace.isSample { return "chevron.left.forwardslash.chevron.right" }
        if workspace.isGitHub { return "arrow.triangle.branch" }
        if workspace.isSSH { return "terminal" }
        return "folder.fill"
    }

    private var glyphColor: Color {
        if workspace.isSample { return IDETheme.azure }
        if workspace.isGitHub { return IDETheme.azure }
        if workspace.isSSH { return IDETheme.emerald }
        return IDETheme.secondary
    }

    var body: some View {
        HStack(spacing: 14) {
            PocketIconTile(systemImage: glyph, color: glyphColor)

            VStack(alignment: .leading, spacing: 3) {
                Text(workspace.name)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(IDETheme.primary)
                    .lineLimit(1)
                Text(workspace.transportLabel)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(IDETheme.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            Image(systemName: "chevron.right")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(IDETheme.muted)
        }
        .padding(.horizontal, 16)
        .frame(minHeight: IDETheme.rowHeight)
        .contentShape(Rectangle())
    }
}

private struct RecentFileRow: View {
    let icon: String
    let title: String
    let subtitle: String
    let accent: Color

    var body: some View {
        HStack(spacing: 14) {
            PocketIconTile(systemImage: icon, color: accent)
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: IDETheme.codeSize, weight: .medium, design: .monospaced))
                    .foregroundStyle(IDETheme.primary)
                    .lineLimit(1)
                Text(subtitle)
                    .font(.system(size: 12))
                    .foregroundStyle(IDETheme.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            Image(systemName: "arrow.up.right")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(IDETheme.muted)
        }
        .padding(.horizontal, 16)
        .frame(minHeight: IDETheme.rowHeight)
        .contentShape(Rectangle())
    }
}

private struct WorkspaceBrowserView: View {
    @State private var workspace: Workspace
    var directoryPath: String
    let onQuickOpen: () -> Void
    let onOpenWebIDE: (String) -> Void
    var onOpenCodespacesHub: ((String) -> Void)? = nil
    let onOpenDefinition: (CodeFile, Int, Int) -> Void

    init(
        workspace: Workspace,
        directoryPath: String = "",
        onQuickOpen: @escaping () -> Void,
        onOpenWebIDE: @escaping (String) -> Void,
        onOpenCodespacesHub: ((String) -> Void)? = nil,
        onOpenDefinition: @escaping (CodeFile, Int, Int) -> Void
    ) {
        _workspace = State(initialValue: workspace)
        self.directoryPath = directoryPath
        self.onQuickOpen = onQuickOpen
        self.onOpenWebIDE = onOpenWebIDE
        self.onOpenCodespacesHub = onOpenCodespacesHub
        self.onOpenDefinition = onOpenDefinition
    }

    @State private var showGit = false
    @State private var showTerminal = false
    @State private var showPorts = false
    @State private var showSideEditor = false
    @State private var sideFile: CodeFile?
    @State private var isSyncing = false
    @State private var syncNote: String?
    @StateObject private var status = ConnectionStatus()
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    private var entries: [WorkspaceEntry] {
        WorkspaceContent.entries(in: workspace, at: directoryPath)
    }

    private var canGit: Bool { workspace.isGitHub || workspace.isSSH }

    var body: some View {
        List {
            if let syncNote {
                Section {
                    Text(syncNote)
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(IDETheme.emerald)
                        .listRowBackground(IDETheme.chassis)
                }
            }

            if entries.isEmpty {
                PocketEmptyStateCard(
                    title: "No files here",
                    systemImage: "folder",
                    description: "This folder is empty or iOS couldn't read its contents."
                )
                .listRowBackground(IDETheme.canvas)
                .listRowSeparator(.hidden)
            } else {
                Section {
                    ForEach(entries) { entry in
                        NavigationLink(value: entry.isDirectory
                            ? NavigationRoute.directory(workspace, entry.relativePath)
                            : NavigationRoute.file(entry.file)) {
                            FileEntryRow(entry: entry)
                        }
                        .listRowBackground(IDETheme.chassis)
                        .listRowSeparatorTint(IDETheme.border)
                        .contextMenu {
                            if horizontalSizeClass == .regular && !entry.isDirectory {
                                Button("Edit beside files", systemImage: "sidebar.right") {
                                    sideFile = entry.file
                                    showSideEditor = true
                                }
                            }
                        }
                    }
                } header: {
                    Text(directoryPath.isEmpty ? "Files" : directoryPath)
                        .font(directoryPath.isEmpty
                            ? .system(size: 17, weight: .semibold)
                            : .system(size: 12, design: .monospaced))
                        .foregroundStyle(IDETheme.secondary)
                        .textCase(nil)
                        .padding(.top, 4)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(IDETheme.canvas)
        .navigationTitle(directoryPath.isEmpty ? workspace.name : URL(fileURLWithPath: directoryPath).lastPathComponent)
        .navigationBarTitleDisplayMode(.inline)
        .pocketNavigationChrome()
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("Quick Open", systemImage: "magnifyingglass", action: onQuickOpen)
                    if canGit {
                        Button("Git", systemImage: "arrow.triangle.branch") { showGit = true }
                    }
                    if workspace.isSSH {
                        Button("Terminal", systemImage: "terminal") { showTerminal = true }
                        Button("Ports", systemImage: "network") { showPorts = true }
                        Button("Send edits to host", systemImage: "arrow.up.circle") {
                            Task { await sendEditsToHost() }
                        }
                        Button("Pull from host", systemImage: "arrow.down.circle") {
                            Task { await pullFromHost() }
                        }
                        .disabled(isSyncing)
                    }
                    if let github = workspace.github {
                        Button("Open in Codespace View", systemImage: "cloud") {
                            onOpenCodespacesHub?(github.fullName)
                        }
                        Button("Open Codespaces Web IDE", systemImage: "globe") {
                            if let url = WebIDEURLBuilder.codespaces(for: github) {
                                onOpenWebIDE(url.absoluteString)
                            }
                        }
                        Button("Pull from GitHub", systemImage: "arrow.down.circle") {
                            Task { await pullFromGitHub() }
                        }
                        .disabled(isSyncing)
                    }
                } label: {
                    Image(systemName: isSyncing ? "arrow.triangle.2.circlepath" : "ellipsis.circle")
                        .frame(minWidth: IDETheme.minimumHitTarget, minHeight: IDETheme.minimumHitTarget)
                }
                .accessibilityLabel("Workspace actions")
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            ConnectionPill(state: status.state) {
                Task { await measureLatency() }
            }
            .background(IDETheme.chassis)
            .overlay(alignment: .top) { Rectangle().fill(IDETheme.elevated).frame(height: 1) }
        }
        .sheet(isPresented: $showGit) {
            NavigationStack {
                GitScreen(workspace: workspace) { workspace = $0 }
            }
        }
        .sheet(isPresented: $showTerminal) {
            TerminalSheet(workspace: workspace)
        }
        .sheet(isPresented: $showPorts) {
            PortsSheet(workspace: workspace)
        }
        .inspector(isPresented: $showSideEditor) {
            if let sideFile {
                NavigationStack {
                    EditorScreenView(file: sideFile, onOpenDefinition: { file, line, column in
                        showSideEditor = false
                        onOpenDefinition(file, line, column)
                    })
                        .id(sideFile.id)
                        .toolbar {
                            ToolbarItem(placement: .topBarLeading) {
                                Button("Close pane", systemImage: "sidebar.right") { showSideEditor = false }
                            }
                        }
                }
                .inspectorColumnWidth(min: 340, ideal: 500, max: 760)
            }
        }
        .onAppear {
            if let latest = WorkspaceLibrary.load().githubBinding(id: workspace.id) {
                workspace.github = latest
            }
            describeConnection()
        }
        .onDisappear { status.reset() }
    }

    /// The pill describes the transport when nothing is measured yet, and turns
    /// into a live latency readout while the workspace is on screen.
    private func describeConnection() {
        if let github = workspace.github {
            status.update(.unmeasured(host: github.fullName, protocolName: "GITHUB"))
        } else if let ssh = workspace.ssh {
            status.update(.unmeasured(host: ssh.label, protocolName: "SSH"))
        } else {
            status.update(.local)
        }
    }

    private func measureLatency() async {
        if let github = workspace.github {
            status.startProbing(host: github.fullName, protocolName: "GITHUB") {
                do {
                    return .success(try await WorkspaceSync.shared.githubLatency(
                        owner: github.owner,
                        repo: github.repo,
                        branch: github.branch
                    ))
                } catch {
                    return .failure(error)
                }
            }
        } else if let ssh = workspace.ssh {
            status.startProbing(host: ssh.label, protocolName: "SSH") {
                do {
                    return .success(try await WorkspaceSync.shared.sshLatency(workspaceID: workspace.id, binding: ssh))
                } catch {
                    return .failure(error)
                }
            }
        }
    }

    private func pullFromGitHub() async {
        guard let binding = workspace.github else { return }
        isSyncing = true
        defer { isSyncing = false }
        do {
            let (updated, conflicts) = try await WorkspaceSync.shared.pullGitHub(binding: binding)
            workspace.github = updated
            var library = WorkspaceLibrary.load()
            library.storeGithub(id: workspace.id, name: workspace.name, binding: updated)
            library.save()
            syncNote = conflicts.isEmpty
                ? "Pulled \(updated.label)"
                : "Pulled; \(conflicts.count) file\(conflicts.count == 1 ? " was" : "s were") edited on both sides."
            Haptics.success()
        } catch {
            syncNote = error.localizedDescription
            Haptics.error()
        }
    }

    private func pullFromHost() async {
        guard let binding = workspace.ssh else { return }
        isSyncing = true
        defer { isSyncing = false }
        do {
            let conflicts = try await WorkspaceSync.shared.pullSSH(workspaceID: workspace.id, binding: binding)
            syncNote = conflicts.isEmpty
                ? "Pulled from \(binding.label)"
                : "Pulled; \(conflicts.count) file\(conflicts.count == 1 ? " was" : "s were") edited on both sides."
            Haptics.success()
        } catch {
            syncNote = error.localizedDescription
            Haptics.error()
        }
    }

    private func sendEditsToHost() async {
        guard let binding = workspace.ssh else { return }
        isSyncing = true
        defer { isSyncing = false }
        do {
            let changes = try await WorkspaceSync.shared.localSSHChanges(workspaceID: workspace.id)
            guard !changes.isEmpty else {
                syncNote = "The host already matches this device."
                return
            }
            let count = try await WorkspaceSync.shared.pushSSH(
                workspaceID: workspace.id,
                binding: binding,
                changes: changes
            )
            syncNote = "Sent \(count) file\(count == 1 ? "" : "s") to \(binding.label)"
            Haptics.success()
        } catch {
            syncNote = error.localizedDescription
            Haptics.error()
        }
    }
}

private struct FileEntryRow: View {
    let entry: WorkspaceEntry

    private var fileAccent: Color {
        switch entry.name.lowercased().split(separator: ".").last {
        case "swift": return IDETheme.coral
        case "md", "txt": return IDETheme.secondary
        case "json", "yaml", "yml", "toml": return IDETheme.amber
        default: return IDETheme.azure
        }
    }

    var body: some View {
        HStack(spacing: 12) {
            PocketIconTile(
                systemImage: entry.isDirectory ? "folder.fill" : "doc.text",
                color: entry.isDirectory ? IDETheme.azure : fileAccent
            )
            VStack(alignment: .leading, spacing: 3) {
                Text(entry.name)
                    .font(.system(size: IDETheme.codeSize, weight: entry.isDirectory ? .medium : .regular, design: .monospaced))
                    .foregroundStyle(IDETheme.primary)
                    .lineLimit(1)
                if !entry.isDirectory {
                    Text(URL(fileURLWithPath: entry.relativePath).deletingLastPathComponent().path == "."
                        ? workspacePathLabel(entry.workspace)
                        : URL(fileURLWithPath: entry.relativePath).deletingLastPathComponent().path)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(IDETheme.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 4)
        }
        .frame(minHeight: 48)
        .contentShape(Rectangle())
    }

    private func workspacePathLabel(_ workspace: Workspace) -> String {
        if workspace.isSample { return "Workspace root" }
        if let github = workspace.github { return github.label }
        if let ssh = workspace.ssh { return ssh.label }
        return "\(workspace.name) · root"
    }
}

private struct QuickOpenSheet: View {
    let workspace: Workspace
    let onSelect: (CodeFile) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var files: [CodeFile] = []

    private var filteredFiles: [CodeFile] {
        guard !query.isEmpty else { return files }
        return files.filter {
            $0.name.localizedCaseInsensitiveContains(query) ||
                $0.relativePath.localizedCaseInsensitiveContains(query)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                if filteredFiles.isEmpty {
                    PocketEmptyStateCard(
                        title: query.isEmpty ? "No text files" : "No matches",
                        systemImage: "magnifyingglass",
                        description: query.isEmpty ? "Add or clone files to search." : "No files matched \"\(query)\"."
                    )
                    .listRowBackground(IDETheme.canvas)
                    .listRowSeparator(.hidden)
                } else {
                    ForEach(filteredFiles) { file in
                        Button {
                            onSelect(file)
                            dismiss()
                        } label: {
                            HStack(spacing: 12) {
                                PocketIconTile(systemImage: "doc.text", color: IDETheme.azure)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(file.name)
                                        .font(.system(size: 15, weight: .medium, design: .monospaced))
                                        .foregroundStyle(IDETheme.primary)
                                    Text(file.relativePath)
                                        .font(.system(size: 11, design: .monospaced))
                                        .foregroundStyle(IDETheme.secondary)
                                        .lineLimit(1)
                                }
                            }
                            .frame(minHeight: 48)
                            .contentShape(Rectangle())
                        }
                        .listRowBackground(IDETheme.chassis)
                        .listRowSeparatorTint(IDETheme.border)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(IDETheme.canvas)
            .navigationTitle("Quick Open")
            .navigationBarTitleDisplayMode(.inline)
            .pocketNavigationChrome()
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .frame(minHeight: IDETheme.minimumHitTarget)
                }
            }
            .searchable(text: $query, prompt: "Search files")
        }
        .task {
            files = WorkspaceContent.allTextFiles(in: workspace)
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}
