import SwiftUI
import UIKit

struct ProviderHubView: View {
    let provider: GitProvider
    @Binding var path: [WelcomeRoute]
    var onOpenWorkspace: (Workspace) -> Void
    var onOpenWebIDE: (String) -> Void

    @AppStorage("ide.codespaces.clientID") private var codespacesClientID = "Ov23litUTLB4dT0LQiBE"
    @AppStorage("ide.gitlab.clientID") private var gitlabClientID = ""

    @State private var isSignedIn = false
    @State private var username: String?
    @State private var repoCount: Int?
    @State private var recentWorkspaces: [Workspace] = []
    @State private var statusMessage: String?
    @State private var errorMessage: String?
    @State private var deviceCode: CodespacesClient.DeviceCode?
    @State private var signInTask: Task<Void, Never>?

    var body: some View {
        VStack(spacing: 0) {
            List {
                Section {
                    HStack(spacing: 12) {
                        Image(provider == .github ? "MarkGitHub" : "MarkGitLab")
                            .resizable()
                            .scaledToFit()
                            .frame(width: 22, height: 22)
                            .frame(width: 44, height: 44)
                            .background(provider.accentColor.opacity(0.16), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                        VStack(alignment: .leading, spacing: 2) {
                            Text(provider.displayName)
                                .font(.headline)
                                .foregroundStyle(IDETheme.primary)
                            Text(isSignedIn ? (username ?? "Connected") : "Not signed in")
                                .font(.caption)
                                .foregroundStyle(isSignedIn ? IDETheme.emerald : IDETheme.secondary)
                        }

                        Spacer()

                        if isSignedIn {
                            Button("Sign Out") {
                                signInTask?.cancel()
                                Task {
                                    await OAuthSessionStore.shared.signOut(provider.oauthProvider)
                                    isSignedIn = false
                                    username = nil
                                    repoCount = nil
                                }
                            }
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(IDETheme.coral)
                            .frame(minHeight: IDETheme.minimumHitTarget)
                        } else {
                            Button(signInTask == nil ? "Sign In" : "Cancel") {
                                if signInTask != nil {
                                    signInTask?.cancel()
                                    OAuthWebSignIn.cancelCurrent()
                                } else {
                                    startSignIn()
                                }
                            }
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(provider.accentColor)
                            .frame(minHeight: IDETheme.minimumHitTarget)
                        }
                    }
                    .padding(.vertical, 4)
                    .listRowBackground(IDETheme.chassis)

                    if provider == .gitlab && !isSignedIn {
                        TextField("GitLab Application ID", text: $gitlabClientID)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .font(.system(size: IDETheme.codeSize, design: .monospaced))
                            .foregroundStyle(IDETheme.primary)
                            .listRowBackground(IDETheme.chassis)
                    }

                    if let deviceCode {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("One-time code copied: \(deviceCode.userCode)")
                                .font(.system(size: IDETheme.codeSize, weight: .semibold, design: .monospaced))
                                .foregroundStyle(IDETheme.azure)
                            Text("Approve in the browser sheet to finish signing in.")
                                .font(.caption)
                                .foregroundStyle(IDETheme.secondary)
                        }
                        .listRowBackground(IDETheme.elevated)
                    }
                }

                Section("Open from \(provider.displayName)") {
                    destinationRow(
                        title: provider.reposTitle,
                        subtitle: "Browse, create, and manage \(provider.reposTitle.lowercased())",
                        systemImage: "folder.fill",
                        badgeCount: repoCount
                    ) {
                        path.append(.repoManage(provider))
                    }

                    destinationRow(
                        title: "Issues",
                        subtitle: "Assigned to you",
                        systemImage: "exclamationmark.circle.fill"
                    ) {
                        statusMessage = "\(provider.displayName) Issues view is queued for the next milestone."
                    }

                    destinationRow(
                        title: provider.requestsTitle,
                        subtitle: "Review and merge",
                        systemImage: "arrow.triangle.pull"
                    ) {
                        statusMessage = "\(provider.displayName) \(provider.requestsTitle) view is queued for the next milestone."
                    }

                    destinationRow(
                        title: provider.cloudWorkspaceTitle,
                        subtitle: provider == .github ? "Native handheld IDE & cloud containers" : "Resume cloud environments",
                        systemImage: "cloud.fill"
                    ) {
                        if provider == .github {
                            path.append(.codespacesHub)
                        } else {
                            onOpenWebIDE("https://gitlab.com/-/ide")
                        }
                    }
                }

                if !recentWorkspaces.isEmpty {
                    Section("Recent") {
                        ForEach(recentWorkspaces) { workspace in
                            Button {
                                onOpenWorkspace(workspace)
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: "arrow.triangle.branch")
                                        .font(.body.weight(.semibold))
                                        .foregroundStyle(provider.accentColor)
                                        .frame(width: 28, height: 28)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(workspace.github?.fullName ?? workspace.name)
                                            .font(.system(size: IDETheme.codeSize, weight: .medium, design: .monospaced))
                                            .foregroundStyle(IDETheme.primary)
                                        Text(workspace.transportLabel)
                                            .font(.caption)
                                            .foregroundStyle(IDETheme.secondary)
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
                }

                if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(IDETheme.coral)
                            .listRowBackground(IDETheme.elevated)
                    }
                }

                if let statusMessage {
                    Section {
                        Text(statusMessage)
                            .font(.footnote)
                            .foregroundStyle(IDETheme.secondary)
                            .listRowBackground(IDETheme.elevated)
                    }
                }
            }
            .scrollContentBackground(.hidden)

            VStack {
                Button {
                    path.append(.clone(.https))
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "arrow.down.doc")
                            .font(.body.weight(.semibold))
                        Text("Clone another repository")
                            .font(.body.weight(.semibold))
                    }
                    .frame(maxWidth: .infinity, minHeight: IDETheme.recommendedHitTarget)
                    .foregroundStyle(IDETheme.primary)
                    .background(IDETheme.elevated, in: RoundedRectangle(cornerRadius: IDETheme.cardRadius, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: IDETheme.cardRadius, style: .continuous)
                            .stroke(IDETheme.muted.opacity(0.3), lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, IDETheme.pageGutter)
            .padding(.vertical, 12)
            .background(IDETheme.thumbBar)
        }
        .background(IDETheme.canvas.ignoresSafeArea())
        .navigationTitle(provider.displayName)
        .navigationBarTitleDisplayMode(.inline)
        .pocketNavigationChrome()
        .task {
            await refreshAccount()
        }
        .onDisappear {
            signInTask?.cancel()
            OAuthWebSignIn.cancelCurrent()
        }
    }

    private func refreshAccount() async {
        let library = WorkspaceLibrary.load()
        recentWorkspaces = library.workspaces().filter { workspace in
            provider == .github ? workspace.isGitHub : false
        }

        isSignedIn = OAuthSessionStore.hasCredential(for: provider.oauthProvider)
        guard isSignedIn else { return }
        do {
            let token = try await OAuthSessionStore.shared.token(for: provider.oauthProvider)
            switch provider {
            case .github:
                let client = GitHubClient(token: token)
                username = try await client.currentUser()
                repoCount = (try? await client.repositories())?.count
            case .gitlab:
                username = try await GitLabOAuthClient().currentUser(token: token)
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func startSignIn() {
        errorMessage = nil
        statusMessage = nil
        switch provider {
        case .github:
            let clientID = codespacesClientID.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !clientID.isEmpty else {
                errorMessage = "GitHub OAuth Client ID is not configured."
                return
            }
            signInTask = Task {
                defer {
                    signInTask = nil
                    deviceCode = nil
                }
                let client = CodespacesClient()
                do {
                    let code = try await client.beginSignIn(clientID: clientID, scope: CodespacesClient.gitScope)
                    try Task.checkCancellation()
                    deviceCode = code
                    UIPasteboard.general.string = code.userCode
                    Task { try? await OAuthWebSignIn.open(code.verificationUri) }
                    let credential = try await client.accessToken(clientID: clientID, code: code)
                    deviceCode = nil
                    OAuthWebSignIn.cancelCurrent()
                    let login = try await client.login(token: credential.accessToken)
                    try Task.checkCancellation()
                    try await OAuthSessionStore.shared.save(credential, for: .github)
                    username = login
                    isSignedIn = true
                    repoCount = (try? await GitHubClient(token: credential.accessToken).repositories())?.count
                    Haptics.success()
                } catch is CancellationError {
                    return
                } catch {
                    errorMessage = error.localizedDescription
                }
            }

        case .gitlab:
            guard BetaScope.nativeGitLabEnabled else {
                errorMessage = "Native GitLab sign-in is not part of this beta. Use GitLab Web IDE instead."
                return
            }
            let clientID = gitlabClientID.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !clientID.isEmpty else {
                errorMessage = "Enter your GitLab Application ID above to sign in with PKCE."
                return
            }
            signInTask = Task {
                defer { signInTask = nil }
                let client = GitLabOAuthClient()
                do {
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
                    username = login
                    isSignedIn = true
                    Haptics.success()
                } catch is CancellationError {
                    return
                } catch {
                    errorMessage = error.localizedDescription
                }
            }
        }
    }

    private func destinationRow(
        title: String,
        subtitle: String,
        systemImage: String,
        badgeCount: Int? = nil,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: systemImage)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(provider.accentColor)
                    .frame(width: 28, height: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.body.weight(.medium))
                        .foregroundStyle(IDETheme.primary)
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(IDETheme.secondary)
                }
                Spacer()
                if let badgeCount {
                    Text("\(badgeCount)")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(IDETheme.elevated, in: Capsule())
                        .foregroundStyle(IDETheme.primary)
                }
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
