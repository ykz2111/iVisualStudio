import SwiftUI

struct AuthHTTPSView: View {
    @Binding var username: String
    @Binding var token: String

    @State private var server = "https://github.com"
    @State private var saveToKeychain = true
    @State private var errorText: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Form {
            Section("Server") {
                TextField("https://github.com", text: $server)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                    .foregroundStyle(IDETheme.primary)
                    .onChange(of: server) { _, _ in errorText = nil }
                    .listRowBackground(IDETheme.chassis)
            }

            Section("Credentials") {
                TextField("Username (any non-blank for GitLab)", text: $username)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .foregroundStyle(IDETheme.primary)
                    .onChange(of: username) { _, _ in errorText = nil }
                    .listRowBackground(IDETheme.chassis)

                SecureField("Personal Access Token", text: $token)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .foregroundStyle(IDETheme.primary)
                    .onChange(of: token) { _, _ in errorText = nil }
                    .listRowBackground(IDETheme.chassis)

                Toggle("Save to Keychain", isOn: $saveToKeychain)
                    .tint(IDETheme.azure)
                    .foregroundStyle(IDETheme.primary)
                    .listRowBackground(IDETheme.chassis)
            }

            if let errorText {
                Section {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(IDETheme.coral)
                        Text(errorText)
                            .font(.footnote)
                            .foregroundStyle(IDETheme.coral)
                    }
                    .listRowBackground(IDETheme.elevated)
                }
            }

            Section {
                Button {
                    save()
                } label: {
                    Text("Save Credentials")
                        .font(.body.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: IDETheme.recommendedHitTarget)
                        .foregroundStyle(IDETheme.onAccent)
                        .background(IDETheme.azure, in: RoundedRectangle(cornerRadius: IDETheme.cardRadius, style: .continuous))
                }
                .buttonStyle(.plain)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            }
        }
        .scrollContentBackground(.hidden)
        .background(IDETheme.canvas.ignoresSafeArea())
        .navigationTitle("HTTPS Sign-in")
        .navigationBarTitleDisplayMode(.inline)
        .pocketNavigationChrome()
    }

    private func save() {
        let trimmedServer = server.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmedServer),
              let scheme = url.scheme?.lowercased(),
              scheme == "https" || scheme == "http",
              let host = url.host, !host.isEmpty else {
            errorText = "Enter a valid server URL (e.g. https://github.com)."
            return
        }
        let trimmedToken = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedToken.isEmpty else {
            errorText = "Personal access token is required."
            return
        }
        if saveToKeychain {
            do {
                try KeychainStore.save(trimmedToken, for: "https.pat.\(host)")
                if host.lowercased().contains("github.com") {
                    try KeychainStore.save(trimmedToken, for: KeychainStore.githubTokenAccount)
                }
            } catch {
                errorText = error.localizedDescription
                return
            }
        }
        token = trimmedToken
        dismiss()
    }
}
