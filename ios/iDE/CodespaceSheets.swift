import SafariServices
import SwiftUI
import UIKit

// MARK: - Container & Environment Sheet

struct CodespaceContainerSheet: View {
    let codespace: CodespacesClient.Codespace
    let workspace: Workspace?
    let devcontainer: CodespaceDevcontainerSummary?
    let isBusy: Bool
    let isSyncing: Bool
    let actionError: String?
    let onStart: () -> Void
    let onStop: () -> Void
    let onRefresh: () -> Void
    let onMirrorOrPull: () -> Void
    let onOpenWebIDE: (URL) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var confirmStop = false
    @State private var copiedURL = false

    private var state: CodespaceLifecycleState { codespace.lifecycleState }

    var body: some View {
        NavigationStack {
            List {
                Section("Container") {
                    HStack(spacing: 12) {
                        PocketIconTile(systemImage: state.symbolName, color: stateColor)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(codespace.title)
                                .font(.headline)
                                .foregroundStyle(IDETheme.primary)
                            Text(codespace.name)
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundStyle(IDETheme.secondary)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 8)
                        HStack(spacing: 5) {
                            Image(systemName: state.symbolName)
                                .font(.system(size: 11, weight: .semibold))
                            Text(state.displayLabel)
                                .font(.system(size: 12, weight: .semibold))
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .foregroundStyle(stateColor)
                        .background(stateColor.opacity(0.14), in: Capsule())
                    }
                    .padding(.vertical, 4)
                    .listRowBackground(IDETheme.chassis)

                    if let repo = codespace.repoFullName {
                        detailRow("Repository", value: repo)
                    }
                    if let gitSummary = codespace.gitSummary {
                        detailRow("Git status", value: gitSummary)
                    }
                    if let machine = codespace.machineSummary {
                        detailRow("Machine", value: machine)
                    }
                    if let idle = codespace.idleTimeoutMinutes {
                        detailRow("Idle timeout", value: "\(idle) min")
                    }
                    if let lastUsed = codespace.lastUsedAt, !lastUsed.isEmpty {
                        detailRow("Last active", value: String(lastUsed.prefix(16)).replacingOccurrences(of: "T", with: " "))
                    }
                }

                if let devcontainer {
                    Section("Devcontainer") {
                        if let name = devcontainer.name {
                            detailRow("Name", value: name)
                        }
                        if let image = devcontainer.image {
                            detailRow("Image", value: image)
                        }
                        if !devcontainer.forwardPorts.isEmpty {
                            detailRow(
                                "Declared ports",
                                value: devcontainer.forwardPorts.map(String.init).joined(separator: ", ")
                            )
                        }
                        if devcontainer.extensionCount > 0 {
                            detailRow("VS Code extensions", value: "\(devcontainer.extensionCount)")
                        }
                        if let postStart = devcontainer.postStartCommand {
                            detailRow("postStart", value: postStart)
                        }
                    }
                }

                Section("Lifecycle & Sync") {
                    if state.isStopped || state.isFailed {
                        Button {
                            Haptics.medium()
                            onStart()
                        } label: {
                            Text(isBusy ? "Starting container…" : "Start Codespace")
                                .font(.system(size: 16, weight: .semibold))
                                .frame(maxWidth: .infinity)
                                .frame(height: IDETheme.recommendedHitTarget)
                                .background(IDETheme.emerald, in: RoundedRectangle(cornerRadius: IDETheme.cardRadius, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(IDETheme.onAccent)
                        .disabled(isBusy)
                        .listRowBackground(IDETheme.chassis)
                    }

                    if state.isRunning {
                        Button {
                            if codespace.gitStatus?.hasUncommittedChanges == true || codespace.gitStatus?.hasUnpushedChanges == true {
                                confirmStop = true
                            } else {
                                Haptics.medium()
                                onStop()
                            }
                        } label: {
                            Label(isBusy ? "Stopping…" : "Stop Codespace", systemImage: "stop.circle")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(IDETheme.coral)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .frame(minHeight: IDETheme.recommendedHitTarget)
                        }
                        .buttonStyle(.plain)
                        .disabled(isBusy)
                        .listRowBackground(IDETheme.chassis)
                    }

                    Button {
                        Haptics.light()
                        onRefresh()
                    } label: {
                        Label("Refresh status", systemImage: "arrow.clockwise")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(IDETheme.primary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .frame(minHeight: IDETheme.minimumHitTarget)
                    }
                    .buttonStyle(.plain)
                    .disabled(isBusy)
                    .listRowBackground(IDETheme.chassis)

                    if codespace.ownerAndRepo != nil {
                        Button {
                            Haptics.light()
                            onMirrorOrPull()
                        } label: {
                            Label(
                                isSyncing
                                    ? "Syncing repository…"
                                    : (workspace == nil ? "Mirror repository natively" : "Pull latest from GitHub"),
                                systemImage: workspace == nil ? "arrow.down.doc" : "arrow.down.circle"
                            )
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(IDETheme.azure)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .frame(minHeight: IDETheme.minimumHitTarget)
                        }
                        .buttonStyle(.plain)
                        .disabled(isSyncing)
                        .listRowBackground(IDETheme.chassis)
                    }
                }

                if let url = codespace.editorURL {
                    Section {
                        Button {
                            Haptics.medium()
                            dismiss()
                            onOpenWebIDE(url)
                        } label: {
                            Label("Open in Browser Web IDE", systemImage: "globe")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(IDETheme.azure)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .frame(minHeight: IDETheme.recommendedHitTarget)
                        }
                        .buttonStyle(.plain)
                        .listRowBackground(IDETheme.chassis)

                        HStack(spacing: IDETheme.minimumGap) {
                            Button {
                                UIPasteboard.general.string = url.absoluteString
                                copiedURL = true
                                Haptics.light()
                            } label: {
                                Text(copiedURL ? "Copied URL" : "Copy URL")
                                    .font(.system(size: 14, weight: .semibold))
                                    .frame(maxWidth: .infinity)
                                    .frame(height: IDETheme.minimumHitTarget)
                                    .background(IDETheme.elevated, in: RoundedRectangle(cornerRadius: IDETheme.cardRadius, style: .continuous))
                                    .overlay {
                                        RoundedRectangle(cornerRadius: IDETheme.cardRadius, style: .continuous)
                                            .strokeBorder(IDETheme.borderStrong, lineWidth: 1)
                                    }
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(copiedURL ? IDETheme.emerald : IDETheme.primary)

                            Button {
                                openURL(url)
                            } label: {
                                Text("Open in Safari")
                                    .font(.system(size: 14, weight: .semibold))
                                    .frame(maxWidth: .infinity)
                                    .frame(height: IDETheme.minimumHitTarget)
                                    .background(IDETheme.elevated, in: RoundedRectangle(cornerRadius: IDETheme.cardRadius, style: .continuous))
                                    .overlay {
                                        RoundedRectangle(cornerRadius: IDETheme.cardRadius, style: .continuous)
                                            .strokeBorder(IDETheme.borderStrong, lineWidth: 1)
                                    }
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(IDETheme.primary)
                        }
                        .listRowBackground(IDETheme.chassis)
                    } header: {
                        Text("Browser Fallback")
                    } footer: {
                        Text("Use the browser IDE when you need VS Code extensions or an interactive web terminal.")
                            .font(.system(size: 12))
                            .foregroundStyle(IDETheme.muted)
                    }
                }

                if let actionError {
                    Section {
                        Text(actionError)
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(IDETheme.coral)
                            .listRowBackground(IDETheme.chassis)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(IDETheme.canvas)
            .navigationTitle("Container")
            .navigationBarTitleDisplayMode(.inline)
            .pocketNavigationChrome()
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .frame(minHeight: IDETheme.minimumHitTarget)
                }
            }
            .alert("Stop Codespace?", isPresented: $confirmStop) {
                Button("Stop Codespace", role: .destructive) {
                    Haptics.medium()
                    onStop()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This Codespace reports uncommitted or unpushed changes in the container. Stopping suspends the container without pushing.")
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func detailRow(_ title: String, value: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(title)
                .font(.subheadline)
                .foregroundStyle(IDETheme.secondary)
            Spacer(minLength: 8)
            Text(value)
                .font(.system(size: 12, design: .monospaced))
                .foregroundStyle(IDETheme.primary)
                .multilineTextAlignment(.trailing)
                .textSelection(.enabled)
        }
        .frame(minHeight: 36)
        .listRowBackground(IDETheme.chassis)
    }

    private var stateColor: Color {
        if state.isRunning { return IDETheme.emerald }
        if state.isTransitioning { return IDETheme.azure }
        if state.isFailed { return IDETheme.coral }
        return IDETheme.amber
    }
}

// MARK: - Codespace Ports Sheet

struct CodespacePortsSheet: View {
    let codespace: CodespacesClient.Codespace
    let devcontainerPorts: [Int]
    let matchingSSHWorkspace: Workspace?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    @State private var pinnedPorts: [Int] = []
    @State private var portInput = ""
    @State private var inputError: String?
    @State private var probeStates: [Int: PortProbeState] = [:]
    @State private var previewURL: IdentifiableURL?
    @State private var showSSHPorts = false
    @State private var copiedPort: Int?

    enum PortProbeState: Equatable {
        case idle
        case probing
        case reachable(Int)
        case unreachable(String)

        var label: String {
            switch self {
            case .idle: return "Not checked"
            case .probing: return "Checking…"
            case .reachable(let code): return "HTTP \(code)"
            case .unreachable(let reason): return reason
            }
        }

        var symbolName: String {
            switch self {
            case .idle: return "circle"
            case .probing: return "arrow.triangle.2.circlepath"
            case .reachable: return "checkmark.circle.fill"
            case .unreachable: return "exclamationmark.circle"
            }
        }

        var color: Color {
            switch self {
            case .idle: return IDETheme.secondary
            case .probing: return IDETheme.azure
            case .reachable: return IDETheme.emerald
            case .unreachable: return IDETheme.amber
            }
        }
    }

    private struct PortEntry: Identifiable {
        let port: Int
        let isDevcontainer: Bool
        let isPinned: Bool
        var id: Int { port }
    }

    private var entries: [PortEntry] {
        let devSet = Set(devcontainerPorts)
        let pinSet = Set(pinnedPorts)
        return Array(devSet.union(pinSet))
            .sorted()
            .map { PortEntry(port: $0, isDevcontainer: devSet.contains($0), isPinned: pinSet.contains($0)) }
    }

    var body: some View {
        NavigationStack {
            List {
                Section("Add Forwarded Port") {
                    HStack(spacing: IDETheme.minimumGap) {
                        TextField("Port (e.g. 3000)", text: $portInput)
                            .keyboardType(.numberPad)
                            .font(.system(size: 14, design: .monospaced))
                            .foregroundStyle(IDETheme.primary)
                            .frame(minHeight: IDETheme.minimumHitTarget)
                            .onChange(of: portInput) { _, _ in inputError = nil }

                        Button {
                            addEnteredPort()
                        } label: {
                            Text("Add")
                                .font(.system(size: 14, weight: .semibold))
                                .padding(.horizontal, 16)
                                .frame(height: IDETheme.minimumHitTarget)
                                .background(IDETheme.emerald, in: RoundedRectangle(cornerRadius: IDETheme.cardRadius, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(IDETheme.onAccent)
                    }
                    .listRowBackground(IDETheme.chassis)

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: IDETheme.minimumGap) {
                            ForEach(CodespacePortURLBuilder.quickPorts, id: \.self) { quickPort in
                                let alreadyAdded = entries.contains { $0.port == quickPort }
                                Button {
                                    Haptics.light()
                                    pinnedPorts = CodespacePinnedPortsStore.addPort(quickPort, forCodespaceName: codespace.name)
                                    Task { await probe(port: quickPort) }
                                } label: {
                                    Text(":\(quickPort)")
                                        .font(.system(size: 13, weight: .semibold, design: .monospaced))
                                        .padding(.horizontal, 14)
                                        .frame(minHeight: IDETheme.minimumHitTarget)
                                        .background(
                                            alreadyAdded ? IDETheme.azure.opacity(0.16) : IDETheme.elevated,
                                            in: Capsule()
                                        )
                                        .overlay(
                                            Capsule()
                                                .stroke(alreadyAdded ? IDETheme.azure : IDETheme.border, lineWidth: 1)
                                        )
                                }
                                .buttonStyle(.plain)
                                .foregroundStyle(alreadyAdded ? IDETheme.azure : IDETheme.primary)
                                .accessibilityLabel("Pin port \(quickPort)")
                            }
                        }
                        .padding(.vertical, 4)
                    }
                    .listRowBackground(IDETheme.chassis)

                    if let inputError {
                        Text(inputError)
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(IDETheme.coral)
                            .listRowBackground(IDETheme.chassis)
                    }
                }

                Section {
                    if entries.isEmpty {
                        PocketEmptyStateCard(
                            title: "No ports pinned",
                            systemImage: "network",
                            description: "Tap a common port above or add a custom port to open its forwarded Codespaces URL."
                        )
                        .listRowBackground(IDETheme.canvas)
                        .listRowSeparator(.hidden)
                    } else {
                        ForEach(entries) { entry in
                            portRow(entry)
                                .listRowBackground(IDETheme.chassis)
                                .listRowSeparatorTint(IDETheme.border)
                                .swipeActions(edge: .trailing) {
                                    if entry.isPinned {
                                        Button("Remove", role: .destructive) {
                                            pinnedPorts = CodespacePinnedPortsStore.removePort(
                                                entry.port,
                                                forCodespaceName: codespace.name
                                            )
                                        }
                                    }
                                }
                        }
                    }
                } header: {
                    Text("Forwarded URLs")
                } footer: {
                    Text("GitHub Codespaces forwards ports at https://<codespace>-<port>.app.github.dev. Private ports sign in via Safari's GitHub session.")
                        .font(.system(size: 12))
                        .foregroundStyle(IDETheme.muted)
                }

                if matchingSSHWorkspace != nil {
                    Section("Live SSH Tunnel Discovery") {
                        Button {
                            showSSHPorts = true
                        } label: {
                            Label("Inspect live host sockets (ss -ltn)", systemImage: "terminal")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(IDETheme.azure)
                                .frame(minHeight: IDETheme.recommendedHitTarget)
                        }
                        .buttonStyle(.plain)
                        .listRowBackground(IDETheme.chassis)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(IDETheme.canvas)
            .navigationTitle("Ports")
            .navigationBarTitleDisplayMode(.inline)
            .pocketNavigationChrome()
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        Task { await probeAll() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .frame(minWidth: IDETheme.minimumHitTarget, minHeight: IDETheme.minimumHitTarget)
                    }
                    .accessibilityLabel("Check all ports")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .frame(minHeight: IDETheme.minimumHitTarget)
                }
            }
            .task {
                pinnedPorts = CodespacePinnedPortsStore.ports(forCodespaceName: codespace.name)
                if codespace.lifecycleState.isRunning {
                    await probeAll()
                }
            }
            .sheet(item: $previewURL) { item in
                SafariPreviewSheet(url: item.url)
                    .ignoresSafeArea()
            }
            .sheet(isPresented: $showSSHPorts) {
                if let matchingSSHWorkspace {
                    PortsSheet(workspace: matchingSSHWorkspace)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func portRow(_ entry: PortEntry) -> some View {
        let portURL = codespace.forwardedPortURL(port: entry.port)
        let probeState = probeStates[entry.port] ?? .idle

        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text(":\(entry.port)")
                    .font(.system(size: 16, weight: .semibold, design: .monospaced))
                    .foregroundStyle(IDETheme.azure)

                Text(entry.isDevcontainer ? "devcontainer" : "pinned")
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(IDETheme.elevated, in: Capsule())
                    .foregroundStyle(IDETheme.secondary)

                Spacer(minLength: 4)

                HStack(spacing: 4) {
                    Image(systemName: probeState.symbolName)
                        .font(.system(size: 11, weight: .semibold))
                    Text(probeState.label)
                        .font(.system(size: 11, design: .monospaced))
                }
                .foregroundStyle(probeState.color)
            }

            if let portURL {
                Text(portURL.absoluteString)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(IDETheme.secondary)
                    .lineLimit(1)
            }

            HStack(spacing: IDETheme.minimumGap) {
                if let portURL {
                    Button {
                        Haptics.medium()
                        previewURL = IdentifiableURL(url: portURL)
                    } label: {
                        Label("Preview", systemImage: "safari")
                            .font(.system(size: 13, weight: .semibold))
                            .padding(.horizontal, 12)
                            .frame(minHeight: IDETheme.minimumHitTarget)
                            .background(IDETheme.elevated, in: RoundedRectangle(cornerRadius: IDETheme.cardRadius, style: .continuous))
                            .overlay {
                                RoundedRectangle(cornerRadius: IDETheme.cardRadius, style: .continuous)
                                    .strokeBorder(IDETheme.borderStrong, lineWidth: 1)
                            }
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(IDETheme.primary)

                    Button {
                        UIPasteboard.general.string = portURL.absoluteString
                        copiedPort = entry.port
                        Haptics.light()
                    } label: {
                        Text(copiedPort == entry.port ? "Copied" : "Copy")
                            .font(.system(size: 13, weight: .semibold))
                            .padding(.horizontal, 12)
                            .frame(minHeight: IDETheme.minimumHitTarget)
                            .background(IDETheme.elevated, in: RoundedRectangle(cornerRadius: IDETheme.cardRadius, style: .continuous))
                            .overlay {
                                RoundedRectangle(cornerRadius: IDETheme.cardRadius, style: .continuous)
                                    .strokeBorder(IDETheme.borderStrong, lineWidth: 1)
                            }
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(copiedPort == entry.port ? IDETheme.emerald : IDETheme.primary)

                    Button {
                        openURL(portURL)
                    } label: {
                        Image(systemName: "arrow.up.right.square")
                            .font(.system(size: 14, weight: .semibold))
                            .frame(width: IDETheme.minimumHitTarget, height: IDETheme.minimumHitTarget)
                            .background(IDETheme.elevated, in: RoundedRectangle(cornerRadius: IDETheme.cardRadius, style: .continuous))
                            .overlay {
                                RoundedRectangle(cornerRadius: IDETheme.cardRadius, style: .continuous)
                                    .strokeBorder(IDETheme.borderStrong, lineWidth: 1)
                            }
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(IDETheme.secondary)
                    .accessibilityLabel("Open port \(entry.port) in Safari")
                }

                Spacer(minLength: 0)

                Button {
                    Task { await probe(port: entry.port) }
                } label: {
                    Image(systemName: "antenna.radiowaves.left.and.right")
                        .font(.system(size: 14, weight: .semibold))
                        .frame(width: IDETheme.minimumHitTarget, height: IDETheme.minimumHitTarget)
                }
                .buttonStyle(.plain)
                .foregroundStyle(IDETheme.azure)
                .accessibilityLabel("Check port \(entry.port)")
            }
        }
        .padding(.vertical, 4)
    }

    private func addEnteredPort() {
        guard let port = CodespacePortURLBuilder.parsePort(portInput) else {
            inputError = "Enter a valid port between 1 and 65535."
            Haptics.error()
            return
        }
        pinnedPorts = CodespacePinnedPortsStore.addPort(port, forCodespaceName: codespace.name)
        portInput = ""
        inputError = nil
        Haptics.success()
        Task { await probe(port: port) }
    }

    private func probeAll() async {
        for entry in entries {
            await probe(port: entry.port)
        }
    }

    private func probe(port: Int) async {
        guard let url = codespace.forwardedPortURL(port: port) else {
            probeStates[port] = .unreachable("Invalid host")
            return
        }
        probeStates[port] = .probing
        var request = URLRequest(url: url)
        request.httpMethod = "HEAD"
        request.timeoutInterval = 5
        do {
            let (_, response) = try await URLSession.shared.data(for: request)
            if let http = response as? HTTPURLResponse {
                probeStates[port] = .reachable(http.statusCode)
            } else {
                probeStates[port] = .unreachable("Unexpected reply")
            }
        } catch {
            probeStates[port] = .unreachable("Closed or auth-gated")
        }
    }
}

private struct IdentifiableURL: Identifiable {
    let url: URL
    var id: URL { url }
}

private struct SafariPreviewSheet: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> SFSafariViewController {
        SFSafariViewController(url: url)
    }

    func updateUIViewController(_ controller: SFSafariViewController, context: Context) {}
}

// MARK: - Codespace Terminal & Tasks Drawer

struct CodespaceTerminalSheet: View {
    let codespace: CodespacesClient.Codespace
    let workspace: Workspace?
    let matchingSSHWorkspace: Workspace?
    let devcontainer: CodespaceDevcontainerSummary?
    let onOpenWebIDE: (URL) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var copiedCommandID: String?

    private var repoTasks: [CodespaceRepoTasks.TaskItem] {
        guard let workspace else { return [] }
        return CodespaceRepoTasks.load(from: workspace)
    }

    var body: some View {
        Group {
            if let matchingSSHWorkspace {
                TerminalSheet(workspace: matchingSSHWorkspace)
            } else {
                tasksAndWebTerminalSheet
            }
        }
    }

    private var tasksAndWebTerminalSheet: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 12) {
                        PocketIconTile(
                            systemImage: codespace.lifecycleState.symbolName,
                            color: codespace.lifecycleState.isRunning ? IDETheme.emerald : IDETheme.amber
                        )
                        VStack(alignment: .leading, spacing: 3) {
                            Text(codespace.lifecycleState.isRunning ? "Container ready" : "Container \(codespace.lifecycleState.displayLabel.lowercased())")
                                .font(.headline)
                                .foregroundStyle(IDETheme.primary)
                            Text("GitHub Codespaces shells run inside the browser IDE or over an SSH-enabled DevContainer.")
                                .font(.caption)
                                .foregroundStyle(IDETheme.secondary)
                        }
                    }
                    .padding(.vertical, 4)
                    .listRowBackground(IDETheme.chassis)
                }

                if let devcontainer, devcontainer.postCreateCommand != nil || devcontainer.postStartCommand != nil {
                    Section("Devcontainer Lifecycle Commands") {
                        if let create = devcontainer.postCreateCommand {
                            commandCopyRow(id: "postCreate", title: "postCreateCommand", command: create)
                        }
                        if let start = devcontainer.postStartCommand {
                            commandCopyRow(id: "postStart", title: "postStartCommand", command: start)
                        }
                    }
                }

                if !repoTasks.isEmpty {
                    Section("Project Tasks (.vscode/tasks.json)") {
                        ForEach(repoTasks) { task in
                            commandCopyRow(id: task.id, title: task.label, command: task.command)
                        }
                    }
                } else if workspace == nil {
                    Section {
                        PocketEmptyStateCard(
                            title: "Mirror repository to inspect tasks",
                            systemImage: "list.bullet.rectangle",
                            description: "Once mirrored, .vscode/tasks.json and devcontainer commands appear here for one-tap copy."
                        )
                        .listRowBackground(IDETheme.canvas)
                        .listRowSeparator(.hidden)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(IDETheme.canvas)
            .navigationTitle("Shell & Tasks")
            .navigationBarTitleDisplayMode(.inline)
            .pocketNavigationChrome()
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .frame(minHeight: IDETheme.minimumHitTarget)
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if let url = codespace.editorURL {
                    VStack(spacing: 0) {
                        Button {
                            Haptics.medium()
                            dismiss()
                            onOpenWebIDE(url)
                        } label: {
                            Label("Open Terminal in Browser IDE", systemImage: "terminal.fill")
                                .font(.system(size: 16, weight: .semibold))
                                .frame(maxWidth: .infinity)
                                .frame(height: IDETheme.recommendedHitTarget)
                                .background(IDETheme.emerald, in: RoundedRectangle(cornerRadius: IDETheme.cardRadius, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(IDETheme.onAccent)
                    }
                    .padding(.horizontal, IDETheme.pageGutter)
                    .padding(.vertical, 12)
                    .background(IDETheme.thumbBar)
                    .overlay(alignment: .top) {
                        Rectangle().fill(IDETheme.border).frame(height: 1)
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func commandCopyRow(id: String, title: String, command: String) -> some View {
        Button {
            UIPasteboard.general.string = command
            copiedCommandID = id
            Haptics.light()
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(IDETheme.primary)
                    Text(command)
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(IDETheme.secondary)
                        .lineLimit(2)
                }
                Spacer(minLength: 8)
                Text(copiedCommandID == id ? "Copied" : "Copy")
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .foregroundStyle(copiedCommandID == id ? IDETheme.emerald : IDETheme.azure)
            }
            .frame(minHeight: IDETheme.recommendedHitTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowBackground(IDETheme.chassis)
        .listRowSeparatorTint(IDETheme.border)
    }
}
