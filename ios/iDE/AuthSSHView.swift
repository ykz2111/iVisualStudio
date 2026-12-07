import SwiftUI

struct AuthSSHView: View {
    @Binding var host: String
    @Binding var port: String
    @Binding var username: String
    @Binding var remotePath: String
    @Binding var privateKey: String
    @Binding var passphrase: String
    @Binding var trustState: SSHHostTrustState

    @State private var generatedPublicKey: String?
    @State private var showPassphrase = false
    @State private var errorText: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Form {
            Section("Host & Target") {
                TextField("Host (e.g. github.com)", text: $host)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .foregroundStyle(IDETheme.primary)
                    .listRowBackground(IDETheme.chassis)

                TextField("Port (22)", text: $port)
                    .keyboardType(.numberPad)
                    .foregroundStyle(IDETheme.primary)
                    .listRowBackground(IDETheme.chassis)

                TextField("Username (e.g. git or ubuntu)", text: $username)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .foregroundStyle(IDETheme.primary)
                    .listRowBackground(IDETheme.chassis)

                TextField("Remote path (e.g. /home/dev/project)", text: $remotePath)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .foregroundStyle(IDETheme.primary)
                    .listRowBackground(IDETheme.chassis)
            }

            Section("SSH Key") {
                Button {
                    let generated = OpenSSHKey.generate()
                    privateKey = generated.privateKey
                    generatedPublicKey = generated.publicKey
                    try? KeychainStore.save(generated.privateKey, for: KeychainStore.sshKeyAccount)
                    Haptics.light()
                } label: {
                    Label("Generate Ed25519 Key on Device", systemImage: "key.horizontal")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(IDETheme.azure)
                        .frame(minHeight: IDETheme.minimumHitTarget)
                }
                .buttonStyle(.plain)
                .listRowBackground(IDETheme.chassis)

                if let generatedPublicKey {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("PUBLIC KEY")
                            .font(.system(size: 10, weight: .semibold, design: .monospaced))
                            .foregroundStyle(IDETheme.secondary)
                        Text(generatedPublicKey)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(IDETheme.primary)
                            .textSelection(.enabled)
                        Button {
                            UIPasteboard.general.string = generatedPublicKey
                            Haptics.light()
                        } label: {
                            Text("Copy public key")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(IDETheme.azure)
                                .frame(minHeight: IDETheme.minimumHitTarget)
                        }
                        .buttonStyle(.plain)
                    }
                    .listRowBackground(IDETheme.elevated)
                }

                TextEditor(text: $privateKey)
                    .font(.system(size: IDETheme.codeSize, design: .monospaced))
                    .foregroundStyle(IDETheme.primary)
                    .frame(minHeight: 110)
                    .scrollContentBackground(.hidden)
                    .listRowBackground(IDETheme.chassis)

                HStack {
                    Group {
                        if showPassphrase {
                            TextField("Key passphrase (optional)", text: $passphrase)
                        } else {
                            SecureField("Key passphrase (optional)", text: $passphrase)
                        }
                    }
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .foregroundStyle(IDETheme.primary)

                    Button(showPassphrase ? "Hide" : "Show") {
                        showPassphrase.toggle()
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(IDETheme.azure)
                }
                .listRowBackground(IDETheme.chassis)
            }

            Section("Host-Key Trust") {
                hostTrustCard
                    .listRowBackground(IDETheme.elevated)
            }

            if let errorText {
                Section {
                    Text(errorText)
                        .font(.footnote)
                        .foregroundStyle(IDETheme.coral)
                        .listRowBackground(IDETheme.elevated)
                }
            }

            Section {
                Button {
                    saveAndDismiss()
                } label: {
                    Text("Save SSH Settings")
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
        .navigationTitle("SSH Key")
        .navigationBarTitleDisplayMode(.inline)
        .pocketNavigationChrome()
        .task {
            if privateKey.isEmpty, let stored = KeychainStore.read(KeychainStore.sshKeyAccount) {
                privateKey = stored
            }
        }
    }

    @ViewBuilder
    private var hostTrustCard: some View {
        switch trustState {
        case .untrusted(let fingerprint):
            VStack(alignment: .leading, spacing: 8) {
                Label("Not yet trusted", systemImage: "shield.lefthalf.filled")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(IDETheme.amber)
                Text(fingerprint)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(IDETheme.secondary)
                Text("Compare with the fingerprint your host publishes before you trust it.")
                    .font(.caption)
                    .foregroundStyle(IDETheme.muted)
                Button("Trust Host Key") {
                    trustState = .trusted(fingerprint: fingerprint)
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(IDETheme.azure)
                .frame(minHeight: IDETheme.minimumHitTarget)
            }
            .padding(.vertical, 4)

        case .trusted(let fingerprint):
            VStack(alignment: .leading, spacing: 6) {
                Label("Host key trusted", systemImage: "checkmark.shield.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(IDETheme.emerald)
                Text(fingerprint)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(IDETheme.secondary)
            }
            .padding(.vertical, 4)

        case .changedKeyWarning(let expected, let actual):
            VStack(alignment: .leading, spacing: 8) {
                Label("Host key changed!", systemImage: "exclamationmark.shield.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(IDETheme.coral)
                Text("This may indicate a MITM attack or server reprovision.\nExpected: \(expected)\nObserved: \(actual)")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(IDETheme.secondary)
                HStack(spacing: 12) {
                    Button("Accept New Key") {
                        trustState = .trusted(fingerprint: actual)
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(IDETheme.coral)
                    .frame(minHeight: IDETheme.minimumHitTarget)

                    Button("Reject") {
                        errorText = "Connection blocked until the host key is verified."
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(IDETheme.secondary)
                    .frame(minHeight: IDETheme.minimumHitTarget)
                }
            }
            .padding(.vertical, 4)
        }
    }

    private func saveAndDismiss() {
        let trimmedHost = host.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedHost.isEmpty else {
            errorText = "Host is required."
            return
        }
        guard let portNum = Int(port.trimmingCharacters(in: .whitespacesAndNewlines)), (1...65535).contains(portNum) else {
            errorText = "Port must be between 1 and 65535."
            return
        }
        if !privateKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            try? KeychainStore.save(privateKey, for: KeychainStore.sshKeyAccount)
        }
        dismiss()
    }
}
