import Foundation

public enum Provider: String, Codable, Sendable, CaseIterable, Identifiable {
    case github, gitlab, gitea, bitbucket, azure
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .github: "GitHub"
        case .gitlab: "GitLab"
        case .gitea: "Gitea"
        case .bitbucket: "Bitbucket"
        case .azure: "Azure DevOps"
        }
    }
    public var defaultHost: String {
        switch self {
        case .github: "github.com"
        case .gitlab: "gitlab.com"
        case .gitea: ""
        case .bitbucket: "bitbucket.org"
        case .azure: "dev.azure.com"
        }
    }
    /// Providers whose REST API Meow Git can call (verify token, orgs, create repo).
    public var hasAPI: Bool { self == .github || self == .gitlab }
}

/// A git hosting account: identity here, secret (PAT) in the Keychain keyed by `id`.
public struct Account: Codable, Sendable, Identifiable, Hashable {
    public var id: String
    public var provider: Provider
    public var host: String
    public var username: String
    public init(id: String = UUID().uuidString, provider: Provider, host: String, username: String) {
        self.id = id; self.provider = provider; self.host = host.lowercased(); self.username = username
    }
    public var label: String { "\(username)@\(host)" }
    var keychainKey: String { "account:\(id)" }
}

/// Accounts, their tokens and the per-repo account choice.
/// Credential lookup order for a repo: chosen account (if it matches the host) → first account for the host →
/// legacy per-host token.
public final class AccountStore: @unchecked Sendable {
    public static let shared = AccountStore()
    private let defaults: UserDefaults
    private let lock = NSLock()
    private let tokens: (save: (String, HostCredential) throws -> Void, load: (String) -> HostCredential?, delete: (String) -> Void)

    public init(defaults: UserDefaults = .standard, keychainPrefix: String? = nil) {
        self.defaults = defaults
        if let prefix = keychainPrefix {
            // In-memory secrets, used by tests so they never touch the real Keychain.
            nonisolated(unsafe) var mem: [String: HostCredential] = [:]
            let lock = NSLock()
            tokens = ({ k, c in lock.lock(); mem[prefix + k] = c; lock.unlock() },
                      { k in lock.lock(); defer { lock.unlock() }; return mem[prefix + k] },
                      { k in lock.lock(); mem[prefix + k] = nil; lock.unlock() })
        } else {
            tokens = ({ try TokenStore.save(host: $0, $1) }, { TokenStore.load(host: $0) }, { TokenStore.delete(host: $0) })
        }
    }

    public var accounts: [Account] {
        lock.lock(); defer { lock.unlock() }
        guard let data = defaults.data(forKey: "accounts.v1") else { return [] }
        return (try? JSONDecoder().decode([Account].self, from: data)) ?? []
    }

    private func store(_ list: [Account]) {
        defaults.set(try? JSONEncoder().encode(list), forKey: "accounts.v1")
    }

    @discardableResult
    public func add(_ account: Account, token: String) throws -> Account {
        try tokens.save(account.keychainKey, HostCredential(username: account.username, token: token))
        lock.lock(); defer { lock.unlock() }
        var list: [Account] = []
        if let data = defaults.data(forKey: "accounts.v1") { list = (try? JSONDecoder().decode([Account].self, from: data)) ?? [] }
        list.removeAll { $0.id == account.id }
        list.append(account)
        store(list)
        return account
    }

    public func remove(_ account: Account) {
        tokens.delete(account.keychainKey)
        lock.lock(); defer { lock.unlock() }
        var list: [Account] = []
        if let data = defaults.data(forKey: "accounts.v1") { list = (try? JSONDecoder().decode([Account].self, from: data)) ?? [] }
        list.removeAll { $0.id == account.id }
        store(list)
        var map = defaults.dictionary(forKey: "repoAccount.v1") as? [String: String] ?? [:]
        map = map.filter { $0.value != account.id }
        defaults.set(map, forKey: "repoAccount.v1")
    }

    public func token(for account: Account) -> HostCredential? { tokens.load(account.keychainKey) }
    public func hasToken(_ account: Account) -> Bool { token(for: account) != nil }

    // MARK: Per-repo choice

    public func selectedAccountId(forRepo path: String) -> String? {
        (defaults.dictionary(forKey: "repoAccount.v1") as? [String: String])?[path]
    }

    public func select(accountId: String?, forRepo path: String) {
        var map = defaults.dictionary(forKey: "repoAccount.v1") as? [String: String] ?? [:]
        map[path] = accountId
        defaults.set(map, forKey: "repoAccount.v1")
    }

    public func selectedAccount(forRepo path: String) -> Account? {
        selectedAccountId(forRepo: path).flatMap { id in accounts.first { $0.id == id } }
    }

    /// Credential for `host`, preferring the repo's chosen account.
    public func credential(host: String, repo: String?) -> HostCredential? {
        let host = host.lowercased()
        let list = accounts
        if let repo, let chosen = selectedAccount(forRepo: repo), chosen.host == host, let c = token(for: chosen) { return c }
        if let any = list.first(where: { $0.host == host }), let c = token(for: any) { return c }
        return TokenStore.load(host: host)   // legacy per-host token
    }

    public func provider(forRepo path: String?) -> CredentialProvider {
        { [self] host in credential(host: host, repo: path) }
    }
}
