import Foundation
import Security

/// Keychain storage for credentials scoped to this app.
enum KeychainStore {
    private static let service = "com.groovelabs.ide.credentials"

    static func save(_ value: String, for account: String) throws {
        guard let data = value.data(using: .utf8) else {
            throw KeychainError.encoding
        }
        remove(account)
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        ]
        query[kSecAttrSynchronizable as String] = false
        let status = SecItemAdd(query as CFDictionary, nil)
        guard status == errSecSuccess else {
            throw KeychainError.status(status)
        }
    }

    static func read(_ account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func remove(_ account: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
    }

    static func removeAll() throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service
        ]
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw KeychainError.status(status)
        }
    }

    static let githubTokenAccount = "github.token"
    static let sshPasswordAccount = "ssh.password"
    static let sshKeyAccount = "ssh.privatekey"
    static let assistKeyAccount = "assist.key"

    static func sshWorkspaceKeyAccount(for id: String) -> String {
        "\(sshKeyAccount).\(WorkspaceStorage.sanitize(id))"
    }

    static func sshWorkspacePasswordAccount(for id: String) -> String {
        "\(sshPasswordAccount).\(WorkspaceStorage.sanitize(id))"
    }

    static func sshFingerprintAccount(for id: String) -> String {
        "ssh.fingerprint.\(WorkspaceStorage.sanitize(id))"
    }

    enum KeychainError: LocalizedError {
        case encoding
        case status(OSStatus)

        var errorDescription: String? {
            switch self {
            case .encoding:
                return "The credential could not be encoded for the Keychain."
            case .status(let status):
                return "The Keychain rejected the credential (OSStatus \(status))."
            }
        }
    }
}
