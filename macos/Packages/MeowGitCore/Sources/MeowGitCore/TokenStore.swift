import Foundation
import Security

public struct HostCredential: Sendable, Equatable {
    public var username: String
    public var token: String
    public init(username: String, token: String) { self.username = username; self.token = token }
}

/// Personal access tokens, one per git host, kept in the macOS Keychain.
public enum TokenStore {
    static let service = "com.cuongquachc.meow-git.tokens"

    private static func query(_ host: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: host.lowercased()]
    }

    public static func save(host: String, _ credential: HostCredential) throws {
        let data = Data("\(credential.username)\n\(credential.token)".utf8)
        let status = SecItemUpdate(query(host) as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecItemNotFound {
            var item = query(host)
            item[kSecValueData as String] = data
            let add = SecItemAdd(item as CFDictionary, nil)
            guard add == errSecSuccess else { throw keychainError(add) }
        } else if status != errSecSuccess {
            throw keychainError(status)
        }
    }

    public static func load(host: String) -> HostCredential? {
        var q = query(host)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess,
              let data = out as? Data, let text = String(data: data, encoding: .utf8) else { return nil }
        let parts = text.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false)
        guard parts.count == 2 else { return nil }
        return HostCredential(username: String(parts[0]), token: String(parts[1]))
    }

    public static func delete(host: String) {
        SecItemDelete(query(host) as CFDictionary)
    }

    private static func keychainError(_ status: OSStatus) -> GitError {
        let msg = SecCopyErrorMessageString(status, nil) as String? ?? "Keychain error \(status)"
        return GitError(args: ["keychain"], exitCode: status, stderr: msg)
    }
}

public typealias CredentialProvider = @Sendable (_ host: String) -> HostCredential?
