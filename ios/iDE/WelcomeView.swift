import SwiftUI

struct WelcomeView: View {
    var onOpenWorkspace: (Workspace) -> Void
    var onOpenWebIDE: (String) -> Void
    var onOpenCodespace: ((CodespacesClient.Codespace) -> Void)? = nil

    @State private var path: [WelcomeRoute] = []
    @State private var httpsUsername = ""
    @State private var httpsToken = ""
    @State private var sshHost = "github.com"
    @State private var sshPort = "22"
    @State private var sshUsername = "git"
    @State private var sshRemotePath = ""
    @State private var sshKey = ""
    @State private var sshPassphrase = ""
    @State private var sshTrustState: SSHHostTrustState = .untrusted(
        fingerprint: "SHA256:+DiY3wvvV6TuJJhbpZisF/zLDA0zPMSvHdkr4UvCOqU"
    )
    @State private var showLegacyConnections = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack(path: $path) {
            ZStack {
                IDETheme.canvas.ignoresSafeArea()

                VStack(spacing: 0) {
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(spacing: 12) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(IDETheme.azure)
                                    .frame(width: 40, height: 40)
                                Image(systemName: "chevron.left.forwardslash.chevron.right")
                                    .font(.system(size: 18, weight: .bold, design: .monospaced))
                                    .foregroundStyle(IDETheme.onAccent)
                            }
                            Text("Pocket Code")
                                .font(.title3.weight(.semibold))
                                .foregroundStyle(IDETheme.primary)
                        }

                        VStack(alignment: .leading, spacing: 4) {
                            Text("// main.ts")
                                .foregroundStyle(IDETheme.muted)
                            HStack(spacing: 0) {
                                Text("const ").foregroundStyle(IDETheme.violet)
                                Text("repo = ").foregroundStyle(IDETheme.primary)
                                Text("await ").foregroundStyle(IDETheme.violet)
                                Text("open(").foregroundStyle(IDETheme.primary)
                            }
                            Text("  \"your/project\"")
                                .foregroundStyle(IDETheme.emerald)
                            Text(")")
                                .foregroundStyle(IDETheme.primary)
                        }
                        .font(.system(size: IDETheme.codeSize, weight: .medium, design: .monospaced))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(16)
                        .background(IDETheme.chassis, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .stroke(IDETheme.elevated, lineWidth: 1)
                        )
                        .padding(.top, 24)

                        Text("Your whole editor, in your pocket.")
                            .font(.system(size: 30, weight: .bold, design: .rounded))
                            .foregroundStyle(IDETheme.primary)
                            .padding(.top, 24)

                        Text("Sign in to bring your repos, issues and pull requests with you.")
                            .font(.body)
                            .foregroundStyle(IDETheme.secondary)
                            .padding(.top, 8)
                    }
                    .padding(.horizontal, IDETheme.pageGutter)
                    .padding(.top, 12)

                    Spacer()

                    // Primary controls anchored in the bottom 35% thumb arc.
                    VStack(spacing: 12) {
                        providerButton(
                            title: "Continue with GitHub",
                            assetName: "MarkGitHub",
                            accent: IDETheme.azure
                        ) {
                            path.append(.providerHub(.github))
                        }

                        if BetaScope.nativeGitLabEnabled {
                            providerButton(
                                title: "Continue with GitLab",
                                assetName: "MarkGitLab",
                                accent: IDETheme.coral
                            ) {
                                path.append(.providerHub(.gitlab))
                            }
                        }

                        HStack(spacing: 12) {
                            Rectangle().fill(IDETheme.elevated).frame(height: 1)
                            Text("or")
                                .font(.caption)
                                .foregroundStyle(IDETheme.secondary)
                            Rectangle().fill(IDETheme.elevated).frame(height: 1)
                        }

                        Button {
                            path.append(.clone(.publicRepo))
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: "arrow.down.doc")
                                    .font(.body.weight(.semibold))
                                Text("Clone a repository")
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
            .padding(.bottom, 24)
            }
            }
            .pocketNavigationChrome()
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("All Connections") {
                        showLegacyConnections = true
                    }
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(IDETheme.secondary)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .frame(minHeight: IDETheme.minimumHitTarget)
                }
            }
            .sheet(isPresented: $showLegacyConnections) {
                NavigationStack {
                    ConnectScreen(
                        onWorkspace: { workspace in
                            showLegacyConnections = false
                            onOpenWorkspace(workspace)
                        },
                        onOpenWebIDE: { url in
                            showLegacyConnections = false
                            onOpenWebIDE(url)
                        },
                        onOpenCodespace: { codespace in
                            showLegacyConnections = false
                            if let onOpenCodespace {
                                onOpenCodespace(codespace)
                            } else if let url = codespace.editorURL {
                                onOpenWebIDE(url.absoluteString)
                            }
                        }
                    )
                }
            }
            .navigationDestination(for: WelcomeRoute.self) { route in
                switch route {
                case .providerHub(let provider):
                    ProviderHubView(
                        provider: provider,
                        path: $path,
                        onOpenWorkspace: { workspace in
                            onOpenWorkspace(workspace)
                        },
                        onOpenWebIDE: { url in
                            onOpenWebIDE(url)
                            dismiss()
                        }
                    )
                case .clone(let initialMode):
                    CloneRepositoryView(
                        initialMode: initialMode,
                        path: $path,
                        httpsUsername: $httpsUsername,
                        httpsToken: $httpsToken,
                        sshHost: $sshHost,
                        sshPort: $sshPort,
                        sshUsername: $sshUsername,
                        sshRemotePath: $sshRemotePath,
                        sshKey: $sshKey,
                        sshPassphrase: $sshPassphrase,
                        sshTrustState: $sshTrustState,
                        onCloned: { workspace in
                            onOpenWorkspace(workspace)
                        }
                    )
                case .authHTTPS:
                    AuthHTTPSView(
                        username: $httpsUsername,
                        token: $httpsToken
                    )
                case .authSSH:
                    AuthSSHView(
                        host: $sshHost,
                        port: $sshPort,
                        username: $sshUsername,
                        remotePath: $sshRemotePath,
                        privateKey: $sshKey,
                        passphrase: $sshPassphrase,
                        trustState: $sshTrustState
                    )
                case .repoManage(let provider):
                    RepoManageView(
                        provider: provider,
                        onOpenWorkspace: { workspace in
                            onOpenWorkspace(workspace)
                        }
                    )
                case .codespacesHub:
                    CodespacesHubView(
                        onOpenCodespace: { codespace in
                            if let onOpenCodespace {
                                onOpenCodespace(codespace)
                            } else if let url = codespace.editorURL {
                                onOpenWebIDE(url.absoluteString)
                                dismiss()
                            }
                        },
                        onOpenWebIDE: { url in
                            onOpenWebIDE(url)
                            dismiss()
                        }
                    )
                }
            }
        }
    }

    private func providerButton(
        title: String,
        assetName: String,
        accent: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(assetName)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 20, height: 20)
                    .frame(width: 34, height: 34)
                    .background(accent.opacity(0.16), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                Text(title)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(IDETheme.primary)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(IDETheme.muted)
            }
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, minHeight: IDETheme.buttonHeight)
            .background(IDETheme.chassis, in: RoundedRectangle(cornerRadius: IDETheme.cardRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: IDETheme.cardRadius, style: .continuous)
                    .stroke(accent.opacity(0.28), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }
}
