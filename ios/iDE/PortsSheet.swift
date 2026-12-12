import SafariServices
import SwiftUI

/// Lists host sockets and opens a temporary loopback HTTP preview on demand.
struct PortsSheet: View {
    let workspace: Workspace

    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase

    @State private var ports: [ListeningPort] = []
    @State private var isLoading = true
    @State private var error: String?
    @State private var forwardingPort: Int?
    @State private var forward: SSHLocalForward?
    @State private var preview: PortPreview?
    @State private var previewTask: Task<Void, Never>?
    @State private var previewGeneration = UUID()

    var body: some View {
        NavigationStack {
            List {
                if isLoading {
                    Text("Reading listening sockets…")
                        .font(.system(size: 13))
                        .foregroundStyle(IDETheme.secondary)
                        .frame(minHeight: IDETheme.recommendedHitTarget, alignment: .leading)
                        .listRowBackground(IDETheme.chassis)
                } else if ports.isEmpty {
                    PocketEmptyStateCard(
                        title: "No listening ports",
                        systemImage: "network.slash",
                        description: "Start a server on the host, then refresh. The app reads `ss -ltn` over the session."
                    )
                    .listRowBackground(IDETheme.canvas)
                    .listRowSeparator(.hidden)
                } else {
                    ForEach(ports) { port in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 10) {
                                Text("\(port.port)")
                                    .font(.system(size: 15, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(IDETheme.azure)
                                Text(port.address)
                                    .font(.system(size: 12, design: .monospaced))
                                    .foregroundStyle(IDETheme.secondary)
                                Spacer(minLength: 4)
                            }
                            HStack(spacing: IDETheme.minimumGap) {
                                Button {
                                    UIPasteboard.general.string = port.url
                                    Haptics.light()
                                } label: {
                                    Text("Copy URL")
                                        .font(.system(size: 13, weight: .semibold))
                                        .frame(width: 96, height: IDETheme.minimumHitTarget)
                                        .background(IDETheme.elevated, in: RoundedRectangle(cornerRadius: IDETheme.cardRadius, style: .continuous))
                                        .overlay {
                                            RoundedRectangle(cornerRadius: IDETheme.cardRadius, style: .continuous)
                                                .strokeBorder(IDETheme.borderStrong, lineWidth: 1)
                                        }
                                }
                                .buttonStyle(.plain)
                                .foregroundStyle(IDETheme.primary)

                                if let url = URL(string: port.url) {
                                    Button {
                                        Haptics.medium()
                                        // LAN cleartext is handed to Safari via openURL, never loaded in-app WebWorkspaceView.
                                        openURL(url)
                                    } label: {
                                        Text("Open")
                                            .font(.system(size: 13, weight: .semibold))
                                            .frame(width: 88, height: IDETheme.minimumHitTarget)
                                            .background(IDETheme.elevated, in: RoundedRectangle(cornerRadius: IDETheme.cardRadius, style: .continuous))
                                            .overlay {
                                                RoundedRectangle(cornerRadius: IDETheme.cardRadius, style: .continuous)
                                                    .strokeBorder(IDETheme.borderStrong, lineWidth: 1)
                                            }
                                    }
                                    .buttonStyle(.plain)
                                    .foregroundStyle(IDETheme.primary)
                                }
                                Spacer(minLength: 0)
                            }
                            Text(port.url)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(IDETheme.secondary)
                                .lineLimit(1)
                            Button {
                                startPreview(port.port)
                            } label: {
                                Label(
                                    forwardingPort == port.port ? "Starting preview…" : "Preview HTTP over SSH",
                                    systemImage: "lock"
                                )
                                .font(.system(size: 13, weight: .semibold))
                                .frame(minHeight: IDETheme.minimumHitTarget)
                            }
                            .buttonStyle(.borderless)
                            .foregroundStyle(IDETheme.azure)
                            .disabled(forwardingPort != nil)
                        }
                        .padding(.vertical, 4)
                        .listRowBackground(IDETheme.chassis)
                        .listRowSeparatorTint(IDETheme.border)
                    }
                }

                if let error {
                    Section {
                        Text(error)
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(IDETheme.coral)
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
                        Task { await load() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .frame(minWidth: IDETheme.minimumHitTarget, minHeight: IDETheme.minimumHitTarget)
                    }
                    .accessibilityLabel("Refresh ports")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .frame(minHeight: IDETheme.minimumHitTarget)
                }
            }
            .task { await load() }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .sheet(item: $preview, onDismiss: stopPreview) { item in
            SafariPortPreview(url: item.url, onDone: stopPreview)
                .ignoresSafeArea()
        }
        .onDisappear { stopPreview() }
        .onChange(of: scenePhase) { _, value in
            if value == .background { stopPreview() }
        }
    }

    private func startPreview(_ port: Int) {
        guard let binding = workspace.ssh, forwardingPort == nil else { return }
        error = nil
        forwardingPort = port
        let generation = previewGeneration
        previewTask = Task { @MainActor in
            do {
                try await WorkspaceSync.shared.ensureSSHSession(workspaceID: workspace.id, binding: binding)
                try Task.checkCancellation()
                guard let session = await WorkspaceSync.shared.sshConnection(workspaceID: workspace.id) else {
                    throw SSHError.transport("The SSH session closed. Reconnect and try again.")
                }
                let active = try await SSHLocalForward.start(session: session, remotePort: port) { message in
                    guard generation == previewGeneration else { return }
                    stopPreview()
                    error = message
                }
                guard generation == previewGeneration, !Task.isCancelled else {
                    active.stop()
                    return
                }
                forward = active
                preview = PortPreview(url: active.url)
                await active.waitUntilClosed()
                guard generation == previewGeneration, !Task.isCancelled else { return }
                stopPreview()
                error = "The SSH preview session closed."
            } catch {
                guard generation == previewGeneration, !Task.isCancelled else { return }
                stopPreview()
                self.error = error.localizedDescription
            }
        }
    }

    private func stopPreview() {
        previewGeneration = UUID()
        previewTask?.cancel()
        previewTask = nil
        forward?.stop()
        forward = nil
        preview = nil
        forwardingPort = nil
    }

    private func load() async {
        guard let binding = workspace.ssh else {
            error = "Ports are read from an SSH host."
            isLoading = false
            return
        }
        isLoading = true
        error = nil
        defer { isLoading = false }
        do {
            try await WorkspaceSync.shared.ensureSSHSession(workspaceID: workspace.id, binding: binding)
            let result = try await WorkspaceSync.shared.sshRun(
                workspaceID: workspace.id,
                command: "ss -ltnH 2>/dev/null || netstat -ltn 2>/dev/null"
            ) { _, _ in }
            guard result.succeeded else { throw SSHError.commandFailed(result.combined) }
            ports = ListeningPort.parse(result.stdout, host: binding.host)
        } catch {
            self.error = error.localizedDescription
        }
    }
}

private struct PortPreview: Identifiable {
    let url: URL
    var id: URL { url }
}

private struct SafariPortPreview: UIViewControllerRepresentable {
    let url: URL
    let onDone: @MainActor () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onDone: onDone)
    }

    func makeUIViewController(context: Context) -> SFSafariViewController {
        let controller = SFSafariViewController(url: url)
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: SFSafariViewController, context: Context) {}

    @MainActor
    final class Coordinator: NSObject, @preconcurrency SFSafariViewControllerDelegate {
        let onDone: @MainActor () -> Void

        init(onDone: @escaping @MainActor () -> Void) {
            self.onDone = onDone
        }

        func safariViewControllerDidFinish(_ controller: SFSafariViewController) {
            onDone()
        }
    }
}

struct ListeningPort: Identifiable, Hashable {
    let port: Int
    let address: String
    let host: String

    var id: Int { port }

    /// `open in Safari` URL. A wildcard bind is still reachable at the host's
    /// own address from this device.
    var url: String { "http://\(host):\(port)" }

    /// Parses `ss -ltnH` / `netstat -ltn` lines, deduplicating by port.
    static func parse(_ text: String, host: String) -> [ListeningPort] {
        var seen: Set<Int> = []
        var ports: [ListeningPort] = []

        for line in text.components(separatedBy: .newlines) {
            let fields = line.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
            // ss: "LISTEN 0 128 0.0.0.0:3000 0.0.0.0:*"
            // netstat: "tcp4 0 0 127.0.0.1.3000 *.* LISTEN"
            //          "tcp4 0 0 *.3000 *.* LISTEN" — a wildcard bind, one dot only,
            //          so the address is the first field with a "." or ":" and the
            //          port parse below rejects the peer column's placeholders.
            guard let local = fields.first(where: { $0.contains(":") || $0.contains(".") }) else {
                continue
            }
            let candidate = local.contains(":")
                ? local.split(separator: ":").last.map(String.init)
                : local.split(separator: ".").last.map(String.init)
            guard let candidate, let number = Int(candidate), number > 0, number < 65_536 else { continue }
            guard !seen.contains(number) else { continue }
            seen.insert(number)
            ports.append(ListeningPort(port: number, address: local, host: host))
        }
        return ports.sorted { $0.port < $1.port }
    }
}
