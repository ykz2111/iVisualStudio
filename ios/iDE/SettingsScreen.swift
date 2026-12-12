import SwiftUI
import WebKit

/// S13 · Settings, and the one place the Advanced webview toggle lives.
struct SettingsScreen: View {
    @Environment(\.dismiss) private var dismiss

    @AppStorage("ide.haptics.enabled") private var haptics = true
    @AppStorage("ide.appearance") private var appearance: IDEAppearance = .dark
    @AppStorage("ide.theme") private var theme: IDEThemeName = .obsidian
    @AppStorage("ide.editor.codeSize") private var codeSize = 13.5
    @AppStorage("ide.advanced.webview") private var advancedWeb = false
    @AppStorage("ide.advanced.webURL") private var webURL = ""
    @AppStorage("ide.lsp.command") private var lspCommand = ""
    @AppStorage("ide.assist.endpoint") private var assistEndpoint = ""
    @AppStorage("ide.assist.model") private var assistModel = ""
    @State private var assistKey = KeychainStore.read(KeychainStore.assistKeyAccount) ?? ""
    @State private var credentialError: String?
    @State private var isErasingCredentials = false

    var body: some View {
        Form {
            Section("Appearance") {
                Picker("Appearance", selection: $appearance) {
                    ForEach(IDEAppearance.allCases, id: \.self) { mode in
                        Text(mode.rawValue.capitalized).tag(mode)
                    }
                }
                .listRowBackground(IDETheme.chassis)

                Picker("Theme", selection: $theme) {
                    ForEach(IDEThemeName.allCases, id: \.self) { name in
                        Text(name.title).tag(name)
                    }
                }
                .listRowBackground(IDETheme.chassis)
            }

            Section("Editor") {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Code size")
                        Spacer()
                        Text("\(Int(codeSize)) pt")
                            .font(.system(size: 13, design: .monospaced))
                            .foregroundStyle(IDETheme.secondary)
                    }
                    Slider(value: $codeSize, in: 11...20, step: 1)
                        .tint(IDETheme.azure)
                }
                .listRowBackground(IDETheme.chassis)

                Toggle(isOn: $haptics) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Haptics")
                        Text("Light on keys, success on push")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(IDETheme.secondary)
                    }
                }
                .tint(IDETheme.emerald)
                .listRowBackground(IDETheme.chassis)

                NavigationLink {
                    KeyboardToolbarSettingsView()
                } label: {
                    Label("Keyboard toolbar", systemImage: "keyboard")
                        .frame(minHeight: IDETheme.minimumHitTarget)
                }
                .listRowBackground(IDETheme.chassis)
            }
            .font(.system(size: 15))

            Section {
                Toggle(isOn: $advancedWeb) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Web workspace")
                        Text("Remote VS Code in WebKit, never the default surface")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(IDETheme.secondary)
                    }
                }
                .tint(IDETheme.azure)
                .listRowBackground(IDETheme.chassis)

                if advancedWeb {
                    TextField("https://host/?folder=/workspace", text: $webURL)
                        .font(.system(size: 13, design: .monospaced))
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .keyboardType(.URL)
                        .listRowBackground(IDETheme.chassis)
                }

                // Beta scope: the language server and lpBOT are gated off. Their fields appear only when enabled.
                if BetaScope.aiAndLanguageEnabled {
                    TextField("Language server command", text: $lspCommand)
                        .font(.system(size: 13, design: .monospaced))
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .listRowBackground(IDETheme.chassis)

                    TextField("https://host/v1/chat/completions", text: $assistEndpoint)
                        .font(.system(size: 13, design: .monospaced))
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .keyboardType(.URL)
                        .listRowBackground(IDETheme.chassis)

                    TextField("Model name", text: $assistModel)
                        .font(.system(size: 13, design: .monospaced))
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .listRowBackground(IDETheme.chassis)

                    SecureField("Model key (optional)", text: $assistKey)
                        .font(.system(size: 13, design: .monospaced))
                        .listRowBackground(IDETheme.chassis)
                        .onChange(of: assistKey) { _, newValue in
                            if newValue.isEmpty {
                                KeychainStore.remove(KeychainStore.assistKeyAccount)
                            } else {
                                try? KeychainStore.save(newValue, for: KeychainStore.assistKeyAccount)
                            }
                        }
                }
            } header: {
                Text("ADVANCED")
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(IDETheme.secondary)
            } footer: {
                Text(advancedFooter)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(IDETheme.muted)
            }

            Section {
                Button(role: .destructive) {
                    isErasingCredentials = true
                    Task { await eraseCredentials() }
                } label: {
                    Text("Erase stored credentials")
                        .frame(minHeight: IDETheme.recommendedHitTarget)
                }
                .disabled(isErasingCredentials)
                .listRowBackground(IDETheme.chassis)
            } header: {
                Text("CREDENTIALS")
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(IDETheme.secondary)
            } footer: {
                Text("Clears provider OAuth credentials, Web IDE browser sessions, SSH host trust, and the model key. Disconnects active SSH sessions.")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(IDETheme.muted)
            }

            Section("ABOUT") {
                LabeledContent("Version", value: Bundle.main.appVersion)
                    .listRowBackground(IDETheme.chassis)
                LabeledContent("Editor", value: "Native UIKit text view")
                    .listRowBackground(IDETheme.chassis)
                LabeledContent("SSH", value: "swift-nio-ssh")
                    .listRowBackground(IDETheme.chassis)
                LabeledContent("Fonts", value: "System mono")
                    .listRowBackground(IDETheme.chassis)
                NavigationLink {
                    ArchitectureReviewView()
                } label: {
                    Label("Architecture review", systemImage: "doc.text")
                        .frame(minHeight: IDETheme.minimumHitTarget)
                }
                .listRowBackground(IDETheme.chassis)

                NavigationLink {
                    NextStepsView()
                } label: {
                    Label("Next steps research", systemImage: "map")
                        .frame(minHeight: IDETheme.minimumHitTarget)
                }
                .listRowBackground(IDETheme.chassis)
            }
            .font(.system(size: 13, design: .monospaced))
            .listRowSeparatorTint(IDETheme.border)
        }
        .scrollContentBackground(.hidden)
        .background(IDETheme.canvas)
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.inline)
        .pocketNavigationChrome()
        .alert("Couldn't erase credentials", isPresented: Binding(
            get: { credentialError != nil },
            set: { if !$0 { credentialError = nil } }
        )) {
            Button("OK", role: .cancel) { credentialError = nil }
        } message: {
            Text(credentialError ?? "")
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Done") { dismiss() }
                    .frame(minHeight: IDETheme.minimumHitTarget)
            }
        }
    }

    private var advancedFooter: String {
        let base = "The native editor is what makes this app shippable (guideline 4.2). The webview is for a host with no native transport."
        return BetaScope.aiAndLanguageEnabled ? base + " lpBOT sends only the selection, to the endpoint you name." : base
    }

    private func eraseCredentials() async {
        defer { isErasingCredentials = false }
        do {
            var library = WorkspaceLibrary.load()
            library.clearLegacyHostTrust()
            try library.persist()
            await OAuthSessionStore.shared.signOut(.github)
            await OAuthSessionStore.shared.signOut(.codespaces)
            await OAuthSessionStore.shared.signOut(.gitlab)
            try KeychainStore.removeAll()
            await WKWebsiteDataStore.default().removeData(
                ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast
            )
            assistKey = ""
            await WorkspaceSync.shared.disconnectAllSSH()
            Haptics.medium()
        } catch {
            credentialError = error.localizedDescription
        }
    }
}

extension Bundle {
    var appVersion: String {
        let short = infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "\(short) (\(build))"
    }
}
