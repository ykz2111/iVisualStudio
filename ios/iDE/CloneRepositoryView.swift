import SwiftUI

struct CloneRepositoryView: View {
    @State private var mode: CloneMode
    @Binding var path: [WelcomeRoute]
    @Binding var httpsUsername: String
    @Binding var httpsToken: String
    @Binding var sshHost: String
    @Binding var sshPort: String
    @Binding var sshUsername: String
    @Binding var sshRemotePath: String
    @Binding var sshKey: String
    @Binding var sshPassphrase: String
    @Binding var sshTrustState: SSHHostTrustState
    var onCloned: (Workspace) -> Void

    @State private var repoURL = ""
    @State private var branch = ""
    @State private var validationError: String?
    @State private var isCloning = false
    @Environment(\.dismiss) private var dismiss

    init(
        initialMode: CloneMode,
        path: Binding<[WelcomeRoute]>,
        httpsUsername: Binding<String>,
        httpsToken: Binding<String>,
        sshHost: Binding<String>,
        sshPort: Binding<String>,
        sshUsername: Binding<String>,
        sshRemotePath: Binding<String>,
        sshKey: Binding<String>,
        sshPassphrase: Binding<String>,
        sshTrustState: Binding<SSHHostTrustState>,
        onCloned: @escaping (Workspace) -> Void
    ) {
        _mode = State(initialValue: initialMode)
        _path = path
        _httpsUsername = httpsUsername
        _httpsToken = httpsToken
        _sshHost = sshHost
        _sshPort = sshPort
        _sshUsername = sshUsername
        _sshRemotePath = sshRemotePath
        _sshKey = sshKey
        _sshPassphrase = sshPassphrase
        _sshTrustState = sshTrustState
        self.onCloned = onCloned
    }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    Picker("Mode", selection: $mode) {
                        ForEach(CloneMode.allCases) { item in
                            Text(item.rawValue).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(IDETheme.canvas)
                }

                Section(mode == .ssh ? "Remote Target" : "Repository URL") {
                    HStack(spacing: 8) {
                        TextField(placeholderText, text: $repoURL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .keyboardType(.URL)
                            .font(.system(size: IDETheme.codeSize, design: .monospaced))
                            .foregroundStyle(IDETheme.primary)
                            .onChange(of: repoURL) { _, _ in
                                validationError = nil
                            }
                        Button("Paste") {
                            if let pasted = UIPasteboard.general.string {
                                repoURL = pasted.trimmingCharacters(in: .whitespacesAndNewlines)
                                validationError = nil
                            }
                        }
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(IDETheme.azure)
                    }
                    .listRowBackground(IDETheme.chassis)

                    if mode != .ssh {
                        TextField("Branch (optional, defaults to repo default)", text: $branch)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .font(.system(size: IDETheme.codeSize, design: .monospaced))
                            .foregroundStyle(IDETheme.primary)
                            .listRowBackground(IDETheme.chassis)
                    }
                }

                if mode != .ssh {
                    Section("Save To") {
                        HStack(spacing: 12) {
                            Image(systemName: "folder.fill")
                                .foregroundStyle(IDETheme.azure)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Local folder")
                                    .font(.body.weight(.medium))
                                    .foregroundStyle(IDETheme.primary)
                                Text("Pocket Code › \(derivedFolderName)")
                                    .font(.caption)
                                    .foregroundStyle(IDETheme.secondary)
                            }
                        }
                        .frame(minHeight: IDETheme.minimumHitTarget)
                        .listRowBackground(IDETheme.chassis)
                    }
                }

                if mode != .publicRepo {
                    Section("Authentication") {
                        Button {
                            path.append(mode == .https ? .authHTTPS : .authSSH)
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(mode == .https ? "HTTPS Sign-in" : "SSH Key & Host Trust")
                                        .font(.body.weight(.medium))
                                        .foregroundStyle(IDETheme.primary)
                                    Text(authSummary)
                                        .font(.caption)
                                        .foregroundStyle(authSummaryColor)
                                }
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(IDETheme.muted)
                            }
                            .frame(minHeight: IDETheme.minimumHitTarget)
                        }
                        .buttonStyle(.plain)
                        .listRowBackground(IDETheme.chassis)
                    }
                }

                if let validationError {
                    Section {
                        HStack(spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(IDETheme.coral)
                            Text(validationError)
                                .font(.footnote)
                                .foregroundStyle(IDETheme.coral)
                        }
                        .listRowBackground(IDETheme.elevated)
                    }
                }
            }
            .scrollContentBackground(.hidden)

            // Bottom thumb-bar CTA
            VStack(spacing: 8) {
                Button {
                    Task { await performClone() }
                } label: {
                    HStack(spacing: 8) {
                        if isCloning {
                            ProgressView()
                                .tint(IDETheme.onAccent)
                        }
                        Text(isCloning ? "Connecting…" : (mode == .ssh ? "Connect & Mirror" : "Clone Repository"))
                            .font(.body.weight(.semibold))
                    }
                    .frame(maxWidth: .infinity, minHeight: IDETheme.recommendedHitTarget)
                    .foregroundStyle(IDETheme.onAccent)
                    .background(IDETheme.azure, in: RoundedRectangle(cornerRadius: IDETheme.cardRadius, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(isCloning)
            }
            .padding(.horizontal, IDETheme.pageGutter)
            .padding(.vertical, 12)
            .background(IDETheme.thumbBar)
        }
        .background(IDETheme.canvas.ignoresSafeArea())
        .navigationTitle("Clone · \(mode.rawValue)")
        .navigationBarTitleDisplayMode(.inline)
        .pocketNavigationChrome()
    }

    private var derivedFolderName: String {
        if let slug = Self.parseGitHubSlug(repoURL) {
            return slug.repo
        }
        let cleaned = repoURL.trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? "repository" : cleaned
    }

    private var placeholderText: String {
        switch mode {
        case .publicRepo, .https:
            return "https://github.com/owner/repo"
        case .ssh:
            return "/home/dev/project"
        }
    }

    private var authSummary: String {
        switch mode {
        case .publicRepo:
            return "No sign-in required"
        case .https:
            return httpsToken.isEmpty ? "Personal access token required" : "Token configured for \(httpsUsername.isEmpty ? "user" : httpsUsername)"
        case .ssh:
            switch sshTrustState {
            case .trusted:
                return sshKey.isEmpty ? "Host trusted · Key needed" : "\(sshHost):\(sshPort) · Trusted"
            case .untrusted:
                return "Host key not yet trusted"
            case .changedKeyWarning:
                return "Warning: Host key changed"
            }
        }
    }

    private var authSummaryColor: Color {
        switch mode {
        case .publicRepo:
            return IDETheme.secondary
        case .https:
            return httpsToken.isEmpty ? IDETheme.amber : IDETheme.emerald
        case .ssh:
            switch sshTrustState {
            case .trusted: return sshKey.isEmpty ? IDETheme.amber : IDETheme.emerald
            case .untrusted: return IDETheme.amber
            case .changedKeyWarning: return IDETheme.coral
            }
        }
    }

    private func performClone() async {
        let trimmed = repoURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            validationError = "Enter a repository URL or remote path."
            return
        }

        isCloning = true
        validationError = nil
        defer { isCloning = false }

        if mode == .ssh {
            await connectSSH(urlInput: trimmed)
        } else {
            await cloneGitHubHTTPS(urlInput: trimmed)
        }
    }

    private func cloneGitHubHTTPS(urlInput: String) async {
        guard let parsed = Self.parseGitHubSlug(urlInput) else {
            validationError = "Enter a valid GitHub repository URL or owner/repo."
            return
        }

        do {
            let (binding, name) = try await WorkspaceSync.shared.cloneGitHub(
                owner: parsed.owner,
                repo: parsed.repo,
                branch: branch.trimmingCharacters(in: .whitespacesAndNewlines)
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
            onCloned(workspace)
            dismiss()
        } catch {
            validationError = error.localizedDescription
        }
    }

    private func connectSSH(urlInput: String) async {
        if case .changedKeyWarning = sshTrustState {
            validationError = "Resolve the changed SSH host key warning in SSH Key & Host Trust before connecting."
            return
        }

        let resolvedHost = sshHost.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedUser = sshUsername.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedPath = sshRemotePath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? urlInput
            : sshRemotePath.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedPort = Int(sshPort.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 22

        guard !resolvedHost.isEmpty, !resolvedUser.isEmpty else {
            validationError = "Configure SSH host and username in SSH Key & Host Trust."
            return
        }

        let trustedFingerprint: String?
        if case .trusted(let fp) = sshTrustState {
            trustedFingerprint = fp
        } else {
            trustedFingerprint = nil
        }

        let auth: SSHConnection.Auth = sshKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? .password(sshPassphrase)
            : .privateKey(sshKey)

        do {
            let result = try await WorkspaceSync.shared.connectSSH(
                host: resolvedHost,
                port: resolvedPort,
                username: resolvedUser,
                remotePath: resolvedPath,
                auth: auth,
                trustedFingerprint: trustedFingerprint,
                allowSharedCredential: false
            )
            let binding = SSHBinding(
                host: resolvedHost,
                port: resolvedPort,
                username: resolvedUser,
                remotePath: resolvedPath
            )
            let id = "ssh:\(binding.username)@\(binding.host):\(binding.port)/\(binding.remotePath)"
            switch auth {
            case .privateKey(let key):
                try? KeychainStore.save(key, for: KeychainStore.sshWorkspaceKeyAccount(for: id))
                KeychainStore.remove(KeychainStore.sshWorkspacePasswordAccount(for: id))
            case .password(let password):
                try? KeychainStore.save(password, for: KeychainStore.sshWorkspacePasswordAccount(for: id))
                KeychainStore.remove(KeychainStore.sshWorkspaceKeyAccount(for: id))
            }
            var library = WorkspaceLibrary.load()
            library.storeSSH(id: id, name: result.name, binding: binding, fingerprint: result.fingerprint)
            library.save()

            let workspace = Workspace(
                id: id,
                name: result.name,
                rootURL: WorkspaceStorage.workspaceDirectory(for: id),
                ssh: binding
            )
            Haptics.success()
            onCloned(workspace)
            dismiss()
        } catch let error as SSHError {
            switch error {
            case .untrustedHostKey(let observed):
                sshTrustState = .untrusted(fingerprint: observed)
                validationError = "Host key is not yet trusted. Open SSH Key & Host Trust to verify."
            case .hostKeyChanged(let expected, let observed):
                sshTrustState = .changedKeyWarning(expected: expected, actual: observed)
                validationError = "Host key changed! Open SSH Key & Host Trust to inspect."
            default:
                validationError = error.localizedDescription
            }
        } catch {
            validationError = error.localizedDescription
        }
    }

    private static func parseGitHubSlug(_ text: String) -> (owner: String, repo: String)? {
        var cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let url = URL(string: cleaned), let host = url.host?.lowercased(), host.contains("github.com") {
            let parts = url.pathComponents.filter { $0 != "/" }
            guard parts.count >= 2 else { return nil }
            return (parts[0], parts[1].replacingOccurrences(of: ".git", with: ""))
        }
        cleaned = cleaned.replacingOccurrences(of: ".git", with: "")
        let parts = cleaned.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
        guard parts.count == 2 else { return nil }
        return (parts[0], parts[1])
    }
}
