import Foundation

@main
enum SSHWorkspaceUpgradeTests {
    static func main() throws {
        let legacyJSON = """
        {
          "local": [],
          "github": [],
          "ssh": [{
            "id": "ssh:user@example.com:22/work/app",
            "name": "app",
            "host": "example.com",
            "port": 22,
            "username": "user",
            "remotePath": "/work/app",
            "fingerprint": "SHA256:legacy"
          }]
        }
        """
        let data = Data(legacyJSON.utf8)
        var assertions = 0

        var library = try JSONDecoder().decode(WorkspaceLibrary.self, from: data)
        let account = KeychainStore.sshFingerprintAccount(for: "ssh:user@example.com:22/work/app")
        var keychain: [String: String] = [:]
        precondition(library.migrateLegacyFingerprints(
            read: { keychain[$0] },
            save: { keychain[$1] = $0 }
        ))
        assertions += 1
        precondition(keychain[account] == "SHA256:legacy")
        assertions += 1
        precondition(library.ssh[0].fingerprint == nil)
        assertions += 1

        let migratedData = try JSONEncoder().encode(library)
        let migratedJSON = String(data: migratedData, encoding: .utf8)!
        precondition(!migratedJSON.contains("SHA256:legacy"))
        assertions += 1
        let remigrated = try JSONDecoder().decode(WorkspaceLibrary.self, from: migratedData)
        precondition(remigrated.ssh[0].fingerprint == nil)
        assertions += 1
        precondition(keychain[account] != "SHA256:changed")
        assertions += 1

        var failedLibrary = try JSONDecoder().decode(WorkspaceLibrary.self, from: data)
        precondition(!failedLibrary.migrateLegacyFingerprints(read: { _ in nil }, save: { _, _ in }))
        assertions += 1
        precondition(failedLibrary.ssh[0].fingerprint == "SHA256:legacy")
        assertions += 1

        let existing = library.ssh[0]
        precondition(!library.isArchived(id: existing.id))
        library.archiveRemote(id: existing.id)
        var restored = try JSONDecoder().decode(WorkspaceLibrary.self, from: JSONEncoder().encode(library))
        precondition(restored.isArchived(id: existing.id) && restored.ssh.first?.id == existing.id)
        restored.restoreRemote(id: existing.id)
        precondition(!restored.isArchived(id: existing.id) && restored.ssh.first?.id == existing.id)
        failedLibrary.clearLegacyHostTrust()
        precondition(failedLibrary.ssh[0].fingerprint == nil)
        assertions += 4

        precondition(WorkspaceLibrary.canReenroll(existing: existing, folderExists: true))
        assertions += 1
        precondition(!WorkspaceLibrary.canReenroll(existing: existing, folderExists: false))
        assertions += 1
        precondition(!WorkspaceLibrary.canReenroll(existing: nil, folderExists: true))
        assertions += 1

        precondition(WorkspaceLibrary.requiresSharedCredentialConsent(
            allowShared: false,
            usesGlobal: true,
            hasDifferentTrustedHost: true
        ))
        assertions += 1
        precondition(!WorkspaceLibrary.requiresSharedCredentialConsent(
            allowShared: true,
            usesGlobal: true,
            hasDifferentTrustedHost: true
        ))
        assertions += 1
        precondition(!WorkspaceLibrary.requiresSharedCredentialConsent(
            allowShared: false,
            usesGlobal: false,
            hasDifferentTrustedHost: true
        ))
        assertions += 1
        precondition(!WorkspaceLibrary.requiresSharedCredentialConsent(
            allowShared: false,
            usesGlobal: true,
            hasDifferentTrustedHost: false
        ))
        assertions += 1

        print("Passed \(assertions) SSH workspace upgrade assertions")
    }
}
