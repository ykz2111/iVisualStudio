import SwiftUI
import UIKit

/// S2 · Connect — the one form that adds a transport. GitHub first (REST git, no
/// helper binary), then SSH, then the local folder import the home screen owns.
struct ConnectScreen: View {
    let onWorkspace: (Workspace) -> Void
    let onOpenWebIDE: (String) -> Void
    var onOpenCodespace: ((CodespacesClient.Codespace) -> Void)? = nil

    @Environment(\.dismiss) private var dismiss

    private struct SSHTrustPrompt {
        let fingerprint: String
        let changed: Bool

        var message: String {
            if changed {
                return "The server presented a different host key. Compare this fingerprint with the server operator before trusting it:\n\(fingerprint)"
            }
            return "This host key has not been verified before. Compare this fingerprint with the server operator before trusting it:\n\(fingerprint)"
        }
    }

    // GitHub
    @State private var account: String?
    @State private var repositories: [String] = []
    @State private var repository = ""
    @State private var branch = ""
    @State private var githubError: String?
    @State private var cloning = false

    // Codespaces access is separate from the GitHub REST Git token.
    @AppStorage("ide.codespaces.clientID") private var codespacesClientID = "Ov23litUTLB4dT0LQiBE"
    @State private var githubCode: CodespacesClient.DeviceCode?
    @State private var githubSignInTask: Task<Void, Never>?
    @State private var codespacesSignedIn = false
    @State private var codespacesLogin: String?
    @State private var codespaces: [CodespacesClient.Codespace] = []
    @State private var codespacesCode: CodespacesClient.DeviceCode?
    @State private var codespacesTask: Task<Void, Never>?
    @State private var codespacesError: String?

    // Browser editors
    @AppStorage("ide.gitlab.clientID") private var gitlabClientID = ""
    @State private var gitlabLogin: String?
    @State private var gitlabTask: Task<Void, Never>?
    @State private var gitlabProject = ""
    @State private var gitlabBranch = ""
    @State private var webIDEError: String?
    @State private var openVSCodeURL = ""
    @State private var remoteURL = ""

    // SSH
    @State private var host = ""
    @State private var port = "22"
    @State private var username = ""
    @State private var remotePath = ""
    @State private var useKey = true
    @State private var privateKey = ""
    @State private var password = ""
    @State private var generatedPublicKey: String?
    @State private var sshError: String?
    @State private var sshBusy = false
    @State private var sshTrustPrompt: SSHTrustPrompt?
    @State private var sharedSSHHost: String?
    @State private var allowSharedSSHCredential = false

    var body: some View {
        Form {
            githubSection
            codespacesSection
            webIDESection
            openVSCodeSection
            sshSection
            visualStudioSection
            advancedSection
        }
        .scrollContentBackground(.hidden)
        .background(IDETheme.canvas)
        .navigationTitle("Connections")
        .navigationBarTitleDisplayMode(.inline)
        .pocketNavigationChrome()
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Done") { dismiss() }
                    .frame(minHeight: IDETheme.minimumHitTarget)
            }
        }
        .task {
            if OAuthSessionStore.hasCredential(for: .github) { await refreshAccount() }
            if BetaScope.nativeGitLabEnabled, OAuthSessionStore.hasCredential(for: .gitlab) { await refreshGitLabAccount() }
            if privateKey.isEmpty, let stored = KeychainStore.read(KeychainStore.sshKeyAccount) {
                privateKey = stored
            }
        }
        .task {
            codespacesSignedIn = OAuthSessionStore.hasCredential(for: .codespaces)
            if codespacesSignedIn { startCodespacesRequest() }
        }
        .onDisappear {
            codespacesTask?.cancel()
            githubSignInTask?.cancel()
            gitlabTask?.cancel()
            OAuthWebSignIn.cancelCurrent()
        }
        .alert("Verify SSH host key", isPresented: Binding(
            get: { sshTrustPrompt != nil },
            set: { if !$0 { sshTrustPrompt = nil } }
        )) {
            Button("Trust fingerprint") {
                guard let prompt = sshTrustPrompt else { return }
                sshTrustPrompt = nil
                Task { await connectSSH(trustedFingerprint: prompt.fingerprint) }
            }
            Button("Cancel", role: .cancel) { sshTrustPrompt = nil }
        } message: {
            Text(sshTrustPrompt?.message ?? "")
        }
        .alert("Reuse SSH credential?", isPresented: Binding(
            get: { sharedSSHHost != nil },
            set: { if !$0 { sharedSSHHost = nil } }
        )) {
            Button("Use shared credential") {
                allowSharedSSHCredential = true
                sharedSSHHost = nil
                Task { await connectSSH() }
            }
            Button("Cancel", role: .cancel) { sharedSSHHost = nil }
        } message: {
            Text("This credential belongs to a different trusted host. Confirm sharing it with \(sharedSSHHost ?? "this host").")
        }
    }

    private var codespacesSection: some View {
        Section {
            if codespacesSignedIn {
                if let codespacesLogin {
                    LabeledContent("Signed in as", value: codespacesLogin)
                        .listRowBackground(IDETheme.chassis)
                }
                if codespaces.isEmpty, codespacesTask == nil, codespacesError == nil {
                    Text("No Codespaces found for this account.")
                        .foregroundStyle(IDETheme.secondary)
                        .listRowBackground(IDETheme.chassis)
                }
                ForEach(codespaces) { codespace in
                    Button {
                        if let onOpenCodespace {
                            onOpenCodespace(codespace)
                            dismiss()
                        } else if let url = codespace.editorURL {
                            onOpenWebIDE(url.absoluteString)
                            dismiss()
                        }
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: codespace.lifecycleState.symbolName)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(codespace.lifecycleState.isRunning ? IDETheme.emerald : (codespace.lifecycleState.isTransitioning ? IDETheme.azure : IDETheme.amber))
                            VStack(alignment: .leading, spacing: 3) {
                                Text(codespace.repoFullName ?? codespace.title)
                                    .font(.system(size: 14, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(IDETheme.primary)
                                Text([codespace.lifecycleState.displayLabel, codespace.branchName, codespace.machineSummary].compactMap { $0 }.joined(separator: " · "))
                                    .font(.footnote)
                                    .foregroundStyle(IDETheme.secondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(IDETheme.muted)
                        }
                        .frame(minHeight: IDETheme.minimumHitTarget, alignment: .leading)
                    }
                    .listRowBackground(IDETheme.chassis)
                }
                secondaryActionButton("Refresh Codespaces") { startCodespacesRequest() }
                    .disabled(codespacesTask != nil)
                secondaryActionButton("Sign out of Codespaces") {
                    Task { await signOutOfCodespaces() }
                }
                .disabled(codespacesTask != nil)
            } else {
                TextField("GitHub OAuth App client ID", text: $codespacesClientID)
                    .font(.system(size: 14, design: .monospaced))
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .disabled(codespacesTask != nil)
                    .listRowBackground(IDETheme.chassis)
                Text("Use an OAuth App with device flow enabled. This ID also signs in to REST Git above.")
                    .font(.system(size: 13))
                    .foregroundStyle(IDETheme.secondary)
                    .listRowBackground(IDETheme.chassis)
                if let codespacesCode {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Enter this code on GitHub")
                        Text(codespacesCode.userCode)
                            .font(.title2.monospaced())
                            .textSelection(.enabled)
                        Link("Open GitHub verification", destination: codespacesCode.verificationUri)
                            .frame(minHeight: IDETheme.minimumHitTarget)
                    }
                    .listRowBackground(IDETheme.chassis)
                }
                if codespacesTask == nil {
                    secondaryActionButton("Sign in to Codespaces") {
                        startCodespacesRequest(clientID: normalizedCodespacesClientID)
                    }
                    .disabled(normalizedCodespacesClientID.isEmpty)
                }
            }
            if codespacesTask != nil {
                ProgressView(codespacesCode == nil ? "Connecting to GitHub…" : "Waiting for GitHub approval…")
                    .listRowBackground(IDETheme.chassis)
                secondaryActionButton("Cancel") {
                    codespacesTask?.cancel()
                    OAuthWebSignIn.cancelCurrent()
                }
            }
            if let codespacesError { errorRow(codespacesError) }
            secondaryActionButton("Open Codespaces Web IDE", action: openCodespaces)
        } header: {
            badge("BadgeCodespaces", label: "GitHub Codespaces")
        } footer: {
            Text("Register the same OAuth App named \"iVisual-Studio\" with device flow enabled; this ID also signs in to REST Git. Opening a Codespace uses the browser session and may incur GitHub usage charges.")
                .font(.system(size: 12))
                .foregroundStyle(IDETheme.muted)
        }
    }

    private var normalizedCodespacesClientID: String {
        codespacesClientID.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func startCodespacesRequest(clientID: String? = nil) {
        guard codespacesTask == nil else { return }
        codespacesError = nil
        codespacesTask = Task {
            defer {
                codespacesTask = nil
                codespacesCode = nil
            }
            let client = CodespacesClient()
            do {
                let token: String
                if let clientID {
                    let code = try await client.beginSignIn(clientID: clientID)
                    try Task.checkCancellation()
                    codespacesCode = code
                    // One tap: the code lands on the clipboard and the
                    // verification page opens in a browser sheet; approving
                    // there completes the sign-in here.
                    UIPasteboard.general.string = code.userCode
                    Task { try? await OAuthWebSignIn.open(code.verificationUri) }
                    let credential = try await client.accessToken(clientID: clientID, code: code)
                    codespacesCode = nil
                    OAuthWebSignIn.cancelCurrent()
                    token = credential.accessToken
                    let login = try await client.login(token: token)
                    try Task.checkCancellation()
                    try await OAuthSessionStore.shared.save(credential, for: .codespaces)
                    codespacesLogin = login
                } else {
                    token = try await OAuthSessionStore.shared.token(for: .codespaces)
                    codespacesLogin = try await client.login(token: token)
                }
                try Task.checkCancellation()
                codespacesSignedIn = true
                let discovered = try await client.list(token: token)
                try Task.checkCancellation()
                codespaces = discovered.filter { $0.editorURL != nil }
            } catch {
                guard !Task.isCancelled else { return }
                if let failure = error as? CodespacesClient.Failure, case .unauthorized = failure {
                    await signOutOfCodespaces()
                }
                codespacesError = error.localizedDescription
            }
        }
    }

    private func signOutOfCodespaces() async {
        await OAuthSessionStore.shared.signOut(.codespaces)
        codespacesSignedIn = false
        codespacesLogin = nil
        codespaces = []
        codespacesError = nil
    }

    private var webIDESection: some View {
        Section {
            // Beta scope: native GitLab sign-in is gated off. The browser Web IDE links below remain.
            if BetaScope.nativeGitLabEnabled {
                if gitlabLogin != nil {
                    LabeledContent("Signed in to GitLab.com as", value: gitlabLogin ?? "")
                        .listRowBackground(IDETheme.chassis)
                    secondaryActionButton("Sign out of GitLab OAuth") {
                        gitlabTask?.cancel()
                        OAuthWebSignIn.cancelCurrent()
                        Task {
                            await OAuthSessionStore.shared.signOut(.gitlab)
                            gitlabLogin = nil
                        }
                    }
                } else {
                    TextField("GitLab OAuth Application ID", text: $gitlabClientID)
                        .font(.system(size: 14, design: .monospaced))
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .listRowBackground(IDETheme.chassis)
                    secondaryActionButton("Sign in with GitLab") { startGitLabSignIn() }
                        .disabled(gitlabClientID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || gitlabTask != nil)
                    if gitlabTask != nil {
                        ProgressView("Waiting for GitLab confirmation…")
                            .listRowBackground(IDETheme.chassis)
                        secondaryActionButton("Cancel") {
                            gitlabTask?.cancel()
                            OAuthWebSignIn.cancelCurrent()
                        }
                    }
                }
                Text("Register a GitLab application named \"iVisual-Studio\" with the read_user scope and redirect URI ivede://oauth/gitlab. Sign-in opens GitLab in a browser sheet; confirm once and later sign-ins reuse that session. Web IDE uses its own browser sign-in, not these cookies.")
                    .font(.system(size: 13))
                    .foregroundStyle(IDETheme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .listRowBackground(IDETheme.chassis)
            }
            secondaryActionButton("Sign in to GitLab Web IDE (browser)") {
                onOpenWebIDE("https://gitlab.com/users/sign_in")
                dismiss()
            }

            TextField("GitLab project URL or group/project", text: $gitlabProject)
                .font(.system(size: 14, design: .monospaced))
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .keyboardType(.URL)
                .listRowBackground(IDETheme.chassis)

            TextField("Branch (optional)", text: $gitlabBranch)
                .font(.system(size: 14, design: .monospaced))
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .listRowBackground(IDETheme.chassis)

            secondaryActionButton("Open in GitLab Web IDE", action: openGitLabWebIDE)
                .disabled(gitlabWebIDEURL == nil)
                .opacity(gitlabWebIDEURL == nil ? 0.45 : 1)
                .listRowBackground(IDETheme.chassis)

            if let webIDEError {
                errorRow(webIDEError)
            }
        } header: {
            badge("BadgeGitLabIDE", label: "GitLab Web IDE")
        } footer: {
            Text("GitLab accepts a project URL or namespace/project path. Leave the branch blank to use the project's default branch.")
                .font(.system(size: 12))
                .foregroundStyle(IDETheme.muted)
        }
    }

    private var openVSCodeSection: some View {
        Section {
            TextField("https://your-openvscode-server.example", text: $openVSCodeURL)
                .font(.system(size: 14, design: .monospaced))
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .keyboardType(.URL)
                .listRowBackground(IDETheme.chassis)

            secondaryActionButton("Open OpenVSCode Server") {
                guard let url = validatedHTTPSURL(openVSCodeURL) else { return }
                onOpenWebIDE(url.absoluteString)
                dismiss()
            }
            .disabled(validatedHTTPSURL(openVSCodeURL) == nil)
        } header: {
            badge("BadgeOpenVSCodeServer", label: "OpenVSCode Server")
        } footer: {
            Text("Enter the HTTPS address of an existing server. This opens its browser editor; it does not deploy or start a server.")
                .font(.system(size: 12))
                .foregroundStyle(IDETheme.muted)
        }
    }

    private var visualStudioSection: some View {
        Section {
            Text("Visual Studio is a Windows desktop IDE and cannot run here. VS Code for the Web is a separate browser editor.")
                .font(.system(size: 13))
                .foregroundStyle(IDETheme.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .listRowBackground(IDETheme.chassis)

            secondaryActionButton("Open VS Code for the Web") {
                onOpenWebIDE("https://vscode.dev")
                dismiss()
            }
        } header: {
            badge("BadgeVisualStudio", label: "Visual Studio (desktop only)")
        } footer: {
            Text("The browser editor has no local terminal or debugger. Connect an SSH host above for remote files and tasks.")
                .font(.system(size: 12))
                .foregroundStyle(IDETheme.muted)
        }
    }

    private func secondaryActionButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 16, weight: .semibold))
                .frame(maxWidth: .infinity)
                .frame(height: IDETheme.recommendedHitTarget)
                .overlay {
                    RoundedRectangle(cornerRadius: 10)
                        .strokeBorder(IDETheme.secondary.opacity(0.18), lineWidth: 1)
                }
        }
        .buttonStyle(.plain)
        .foregroundStyle(IDETheme.secondary)
        .listRowBackground(IDETheme.chassis)
    }

    private var gitlabWebIDEURL: URL? {
        WebIDEURLBuilder.gitLab(projectURL: gitlabProject, branch: gitlabBranch)
    }

    private func openCodespaces() {
        codespacesError = nil
        let input = repository.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !input.isEmpty else {
            onOpenWebIDE("https://github.com/codespaces")
            dismiss()
            return
        }

        do {
            let parsed = try Self.parseRepository(input)
            guard let url = WebIDEURLBuilder.codespaces(
                owner: parsed.owner,
                repo: parsed.repo,
                branch: branch.trimmingCharacters(in: .whitespacesAndNewlines)
            ) else {
                codespacesError = "Enter a GitHub repository as owner/repository."
                return
            }
            onOpenWebIDE(url.absoluteString)
            dismiss()
        } catch {
            codespacesError = error.localizedDescription
        }
    }

    private func openGitLabWebIDE() {
        guard let url = gitlabWebIDEURL else {
            webIDEError = "Enter a GitLab project URL or namespace/project path."
            return
        }
        webIDEError = nil
        onOpenWebIDE(url.absoluteString)
        dismiss()
    }

    // MARK: GitHub

    private var githubSection: some View {
        Section {
            if let account {
                HStack(spacing: 10) {
                    Image(systemName: "checkmark.seal.fill")
                        .foregroundStyle(IDETheme.emerald)
                    Text("Signed in as \(account)")
                        .font(.system(size: 13, weight: .medium, design: .monospaced))
                        .foregroundStyle(IDETheme.primary)
                    Spacer()
                    Button("Disconnect") {
                        githubSignInTask?.cancel()
                        Task {
                            await OAuthSessionStore.shared.signOut(.github)
                            self.account = nil
                            repositories = []
                        }
                    }
                    .font(.system(size: 13, design: .monospaced))
                    .foregroundStyle(IDETheme.coral)
                    .frame(minHeight: IDETheme.minimumHitTarget)
                }
                .listRowBackground(IDETheme.chassis)
            } else {
                // GitHub device flow authenticates the native REST client without
                // exposing a client secret or importing browser cookies.
                if githubSignInTask == nil {
                    Button {
                        startGithubSignIn()
                    } label: {
                        Text("Sign in with GitHub")
                            .font(.system(size: 17, weight: .semibold))
                            .frame(maxWidth: .infinity)
                            .frame(height: IDETheme.recommendedHitTarget)
                            .background(IDETheme.emerald, in: RoundedRectangle(cornerRadius: 10))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(IDETheme.onAccent)
                    .disabled(normalizedCodespacesClientID.isEmpty)
                    .opacity(normalizedCodespacesClientID.isEmpty ? 0.45 : 1)
                    .listRowBackground(IDETheme.chassis)

                    Group {
                        TextField("GitHub OAuth App client ID", text: $codespacesClientID)
                            .font(.system(size: 14, design: .monospaced))
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                            .listRowBackground(IDETheme.chassis)
                    }

                }

                if let githubCode {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Enter this code on GitHub")
                            Text(githubCode.userCode)
                                .font(.title2.monospaced())
                                .textSelection(.enabled)
                            Link("Open GitHub verification", destination: githubCode.verificationUri)
                                .frame(minHeight: IDETheme.minimumHitTarget)
                        }
                        .listRowBackground(IDETheme.chassis)
                    }

                if githubSignInTask != nil {
                    ProgressView(githubCode == nil ? "Contacting GitHub…" : "Waiting for GitHub approval…")
                        .listRowBackground(IDETheme.chassis)
                    secondaryActionButton("Cancel") {
                        githubSignInTask?.cancel()
                        OAuthWebSignIn.cancelCurrent()
                    }
                }
            }

            TextField("owner/repository", text: $repository)
                .font(.system(size: 14, design: .monospaced))
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .listRowBackground(IDETheme.chassis)

            if !repositories.isEmpty {
                Menu {
                    ForEach(repositories, id: \.self) { name in
                        Button(name) {
                            repository = name
                            Haptics.light()
                        }
                    }
                } label: {
                    Label("Choose from \(repositories.count) repositories", systemImage: "list.bullet")
                        .font(.system(size: 13, design: .monospaced))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .frame(height: IDETheme.recommendedHitTarget)
                }
                .foregroundStyle(IDETheme.azure)
                .listRowBackground(IDETheme.chassis)
            }

            TextField("Branch (default)", text: $branch)
                .font(.system(size: 14, design: .monospaced))
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .listRowBackground(IDETheme.chassis)

            Button {
                Task { await clone() }
            } label: {
                Text(cloning ? "Cloning…" : "Clone workspace")
                    .font(.system(size: 16, weight: .semibold))
                    .frame(maxWidth: .infinity)
                    .frame(height: IDETheme.recommendedHitTarget)
                    .overlay {
                        RoundedRectangle(cornerRadius: 10)
                            .strokeBorder(IDETheme.secondary.opacity(0.18), lineWidth: 1)
                    }
            }
            .buttonStyle(.plain)
            .foregroundStyle(IDETheme.secondary)
            .disabled(account == nil || repository.isEmpty || cloning)
            .listRowBackground(IDETheme.chassis)

            if let githubError {
                errorRow(githubError)
            }
        } header: {
            header("GITHUB · REST GIT")
        } footer: {
            Text("Register an OAuth App named \"iVisual-Studio\" with device flow enabled and enter its client ID above. Sign-in copies the code and opens GitHub's verification page in a browser sheet; REST Git requires repo access. Credentials are kept in the Keychain and refreshed when needed.")
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(IDETheme.muted)
        }
    }

    // MARK: SSH

    private var sshSection: some View {
        Section {
            TextField("host, for example dev.local", text: $host)
                .font(.system(size: 14, design: .monospaced))
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .keyboardType(.URL)
                .listRowBackground(IDETheme.chassis)

            HStack(spacing: 12) {
                TextField("user", text: $username)
                    .font(.system(size: 14, design: .monospaced))
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                TextField("port", text: $port)
                    .font(.system(size: 14, design: .monospaced))
                    .keyboardType(.numberPad)
                    .frame(width: 64)
            }
            .listRowBackground(IDETheme.chassis)

            TextField("/workspace/project", text: $remotePath)
                .font(.system(size: 14, design: .monospaced))
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .listRowBackground(IDETheme.chassis)

            Picker("Authentication", selection: $useKey) {
                Text("Private key").tag(true)
                Text("Password").tag(false)
            }
            .pickerStyle(.segmented)
            .listRowBackground(IDETheme.chassis)

            if useKey {
                Button {
                    let generated = OpenSSHKey.generate()
                    privateKey = generated.privateKey
                    generatedPublicKey = generated.publicKey
                    try? KeychainStore.save(generated.privateKey, for: KeychainStore.sshKeyAccount)
                } label: {
                    Label("Generate an ed25519 key on device", systemImage: "key.horizontal")
                        .font(.system(size: 13, design: .monospaced))
                        .frame(minHeight: IDETheme.recommendedHitTarget)
                }
                .buttonStyle(.plain)
                .foregroundStyle(IDETheme.azure)
                .listRowBackground(IDETheme.chassis)

                if let generatedPublicKey {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("PUBLIC KEY · ADD TO authorized_keys")
                            .font(.system(size: 10, weight: .semibold, design: .monospaced))
                            .foregroundStyle(IDETheme.secondary)
                        Text(generatedPublicKey)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(IDETheme.primary)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                        Button {
                            UIPasteboard.general.string = generatedPublicKey
                            Haptics.light()
                        } label: {
                            Text("Copy public key")
                                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                                .frame(minHeight: IDETheme.minimumHitTarget)
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(IDETheme.azure)
                    }
                    .listRowBackground(IDETheme.chassis)
                }

                TextEditor(text: $privateKey)
                    .font(.system(size: 11, design: .monospaced))
                    .frame(minHeight: 88)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .scrollContentBackground(.hidden)
                    .overlay(alignment: .topLeading) {
                        if privateKey.isEmpty {
                            Text("-----BEGIN OPENSSH PRIVATE KEY-----")
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(IDETheme.muted)
                                .padding(.top, 8)
                                .padding(.leading, 5)
                                .allowsHitTesting(false)
                        }
                    }
                    .listRowBackground(IDETheme.chassis)
                    .onChange(of: privateKey) { _, newValue in
                        if !newValue.isEmpty {
                            try? KeychainStore.save(newValue, for: KeychainStore.sshKeyAccount)
                            KeychainStore.remove(KeychainStore.sshPasswordAccount)
                        }
                    }
            } else {
                SecureField("Password", text: $password)
                    .font(.system(size: 14, design: .monospaced))
                    .listRowBackground(IDETheme.chassis)
                    .onChange(of: password) { _, newValue in
                        if !newValue.isEmpty {
                            try? KeychainStore.save(newValue, for: KeychainStore.sshPasswordAccount)
                        }
                    }
            }

            Button {
                allowSharedSSHCredential = false
                Task { await connectSSH() }
            } label: {
                Text(sshBusy ? "Connecting…" : "Connect host")
                    .font(.system(size: 17, weight: .semibold))
                    .frame(maxWidth: .infinity)
                    .frame(height: IDETheme.recommendedHitTarget)
                    .background(canConnect ? IDETheme.emerald : IDETheme.elevated, in: RoundedRectangle(cornerRadius: 10))
            }
            .buttonStyle(.plain)
            .foregroundStyle(canConnect ? IDETheme.onAccent : IDETheme.muted)
            .disabled(!canConnect || sshBusy)
            .listRowBackground(IDETheme.chassis)

            if let sshError {
                errorRow(sshError)
            }
        } header: {
            badge("BadgeSSHDevContainers", label: "SSH host, including dev containers")
        } footer: {
            Text("Connect to an SSH host, including a dev container with SSH enabled. This does not start a container. Verify the host fingerprint out of band before trusting it.")
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(IDETheme.muted)
        }
    }

    // MARK: Advanced

    private var advancedSection: some View {
        Section {
            TextField("https://remote-editor-or-tunnel", text: $remoteURL)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .listRowBackground(IDETheme.chassis)
            secondaryActionButton("Open remote / tunnel") {
                guard let url = validatedRemoteURL else { return }
                onOpenWebIDE(url.absoluteString)
                dismiss()
            }
            .disabled(validatedRemoteURL == nil)
        } header: {
            header("HTTPS · Remote / tunnels")
        } footer: {
            Text("Open an existing HTTPS browser editor or tunnel URL and sign in there. This does not create a tunnel or clone a generic Git remote. Use SSH above for native remote files and terminals.")
                .font(.system(size: 12))
                .foregroundStyle(IDETheme.muted)
        }
    }

    private var validatedRemoteURL: URL? {
        validatedHTTPSURL(remoteURL)
    }

    private func validatedHTTPSURL(_ text: String) -> URL? {
        guard let url = URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines)),
              url.scheme?.lowercased() == "https", let host = url.host, !host.isEmpty,
              url.user == nil, url.password == nil else { return nil }
        return url
    }

    // MARK: Pieces

    private func header(_ text: String) -> some View {
        let title: String
        switch text {
        case "GITHUB · REST GIT": title = "GitHub"
        case "SSH · swift-nio-ssh": title = "SSH"
        case "ADVANCED": title = "Advanced"
        default: title = text
        }
        return Text(title)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(IDETheme.secondary)
            .textCase(nil)
    }

    private func badge(_ name: String, label: String) -> some View {
        Image(name)
            .resizable()
            .scaledToFit()
            .frame(height: 26)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityLabel(label)
            .accessibilityAddTraits(.isHeader)
    }

    private func errorRow(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(IDETheme.coral)
                .font(.system(size: 12))
            Text(text)
                .font(.system(size: 12, design: .monospaced))
                .foregroundStyle(IDETheme.primary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .listRowBackground(IDETheme.chassis)
    }

    private var canConnect: Bool {
        !host.isEmpty && !username.isEmpty && !remotePath.isEmpty &&
            (useKey ? !privateKey.isEmpty : !password.isEmpty)
    }

    // MARK: Actions

    private func refreshAccount() async {
        do {
            let token = try await OAuthSessionStore.shared.token(for: .github)
            let client = GitHubClient(token: token)
            account = try await client.currentUser()
            repositories = (try? await client.repositories()) ?? []
        } catch {
            account = nil
            githubError = error.localizedDescription
        }
    }

    private func refreshGitLabAccount() async {
        do {
            let token = try await OAuthSessionStore.shared.token(for: .gitlab)
            gitlabLogin = try await GitLabOAuthClient().currentUser(token: token)
        } catch {
            gitlabLogin = nil
            webIDEError = error.localizedDescription
        }
    }

    private func startGitLabSignIn() {
        // Beta scope: native GitLab OAuth is not part of this release.
        guard BetaScope.nativeGitLabEnabled else { return }
        guard gitlabTask == nil else { return }
        webIDEError = nil
        let clientID = gitlabClientID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clientID.isEmpty else { return }
        gitlabTask = Task {
            defer { gitlabTask = nil }
            let client = GitLabOAuthClient()
            do {
                // Authorization code + PKCE in a browser sheet: the user only
                // confirms on gitlab.com and the sheet closes on redirect.
                let pkce = OAuthWebSignIn.pkce()
                let state = OAuthWebSignIn.state()
                guard let authorize = client.authorizationURL(
                    clientID: clientID, state: state, codeChallenge: pkce.challenge
                ) else {
                    throw GitLabOAuthClient.Failure.invalidResponse
                }
                try Task.checkCancellation()
                let callback = try await OAuthWebSignIn.open(authorize)
                let code = try client.authorizationCode(in: callback, expectedState: state)
                try Task.checkCancellation()
                let credential = try await client.exchangeCode(clientID: clientID, code: code, verifier: pkce.verifier)
                try Task.checkCancellation()
                let login = try await client.currentUser(token: credential.accessToken)
                try Task.checkCancellation()
                try await OAuthSessionStore.shared.save(credential, for: .gitlab)
                gitlabLogin = login
                Haptics.success()
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled else { return }
                webIDEError = error.localizedDescription
            }
        }
    }

    private func startGithubSignIn() {
        guard githubSignInTask == nil else { return }
        githubError = nil
        let clientID = normalizedCodespacesClientID
        guard !clientID.isEmpty else { return }
        githubSignInTask = Task {
            defer {
                githubSignInTask = nil
                githubCode = nil
            }
            let client = CodespacesClient()
            do {
                let code = try await client.beginSignIn(clientID: clientID, scope: CodespacesClient.gitScope)
                try Task.checkCancellation()
                githubCode = code
                UIPasteboard.general.string = code.userCode
                Task { try? await OAuthWebSignIn.open(code.verificationUri) }
                let credential = try await client.accessToken(clientID: clientID, code: code)
                githubCode = nil
                OAuthWebSignIn.cancelCurrent()
                let login = try await client.login(token: credential.accessToken)
                try Task.checkCancellation()
                try await OAuthSessionStore.shared.save(credential, for: .github)
                account = login
                repositories = (try? await GitHubClient(token: credential.accessToken).repositories()) ?? []
                Haptics.success()
            } catch {
                guard !Task.isCancelled else { return }
                githubError = error.localizedDescription
            }
        }
    }

    private func clone() async {
        cloning = true
        githubError = nil
        defer { cloning = false }
        do {
            let parsed = try Self.parseRepository(repository)
            let (binding, name) = try await WorkspaceSync.shared.cloneGitHub(
                owner: parsed.owner,
                repo: parsed.repo,
                branch: branch.trimmingCharacters(in: .whitespaces)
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
            onWorkspace(workspace)
            Haptics.success()
            dismiss()
        } catch {
            githubError = error.localizedDescription
        }
    }

    private func connectSSH(trustedFingerprint: String? = nil) async {
        sshBusy = true
        sshError = nil
        defer { sshBusy = false }
        do {
            let auth: SSHConnection.Auth = useKey ? .privateKey(privateKey) : .password(password)
            let result = try await WorkspaceSync.shared.connectSSH(
                host: host.trimmingCharacters(in: .whitespaces),
                port: Int(port) ?? 22,
                username: username.trimmingCharacters(in: .whitespaces),
                remotePath: remotePath.trimmingCharacters(in: .whitespaces),
                auth: auth,
                trustedFingerprint: trustedFingerprint,
                allowSharedCredential: allowSharedSSHCredential
            )
            let binding = SSHBinding(
                host: host.trimmingCharacters(in: .whitespaces),
                port: Int(port) ?? 22,
                username: username.trimmingCharacters(in: .whitespaces),
                remotePath: remotePath.trimmingCharacters(in: .whitespaces)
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
            onWorkspace(workspace)
            Haptics.success()
            dismiss()
        } catch let error as SSHError {
            switch error {
            case .untrustedHostKey(let observed):
                sshTrustPrompt = SSHTrustPrompt(fingerprint: observed, changed: false)
            case .hostKeyChanged(_, let observed):
                sshTrustPrompt = SSHTrustPrompt(fingerprint: observed, changed: true)
            case .sharedCredential(let host):
                sharedSSHHost = host
            default:
                sshError = error.localizedDescription
            }
        } catch {
            sshError = error.localizedDescription
        }
    }

    private static func parseRepository(_ text: String) throws -> (owner: String, repo: String) {
        var value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.hasPrefix("git@github.com:") {
            value = String(value.dropFirst("git@github.com:".count))
        } else if value.contains("://") {
            guard let components = URLComponents(string: value),
                  components.scheme?.lowercased() == "https",
                  components.host?.lowercased() == "github.com",
                  components.user == nil,
                  components.password == nil else {
                throw GitHubError.transport("Use a GitHub repository URL or owner/repository path.")
            }
            value = components.path
        } else if value.hasPrefix("github.com/") {
            value = String(value.dropFirst("github.com/".count))
        }
        value = value.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if value.hasSuffix(".git") { value.removeLast(4) }
        let parts = value.split(separator: "/").map(String.init)
        guard parts.count >= 2, !parts[0].isEmpty, !parts[1].isEmpty else {
            throw GitHubError.transport("Use owner/repository, for example ykz2111/iVisualStudio.")
        }
        return (parts[0], parts[1])
    }
}
