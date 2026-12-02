import Foundation

public struct HostOrg: Codable, Sendable, Identifiable, Hashable {
    public var id: String       // GitHub: login; GitLab: numeric group id
    public var name: String
    public init(id: String, name: String) { self.id = id; self.name = name }
}

public struct CreatedRepo: Sendable, Equatable {
    public var cloneURL: String
    public var webURL: String
}

public struct HostAPIError: LocalizedError, Sendable {
    public var status: Int
    public var message: String
    public var errorDescription: String? { "HTTP \(status): \(message)" }
}

/// REST calls against GitHub (incl. Enterprise) and GitLab (incl. self-hosted) using an account's token.
public struct HostAPI: Sendable {
    public let account: Account
    public let token: String
    let session: URLSession

    public init(account: Account, token: String, session: URLSession = .shared) {
        self.account = account; self.token = token; self.session = session
    }

    var base: URL {
        switch account.provider {
        case .github: URL(string: account.host == "github.com" ? "https://api.github.com" : "https://\(account.host)/api/v3")!
        default: URL(string: "https://\(account.host)/api/v4")!
        }
    }

    private func request(_ path: String, method: String = "GET", body: [String: Any]? = nil) async throws -> Any {
        guard account.provider.hasAPI else { throw HostAPIError(status: 0, message: "\(account.provider.title) API is not supported") }
        var req = URLRequest(url: URL(string: base.absoluteString + path)!)
        req.httpMethod = method
        req.setValue("Meow-Git", forHTTPHeaderField: "User-Agent")
        if account.provider == .github {
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        } else {
            req.setValue(token, forHTTPHeaderField: "PRIVATE-TOKEN")
        }
        if let body {
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        let (data, resp) = try await session.data(for: req)
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        let json = (try? JSONSerialization.jsonObject(with: data)) ?? [:]
        guard (200..<300).contains(status) else {
            let msg = (json as? [String: Any])?["message"] as? String ?? String(data: data, encoding: .utf8) ?? ""
            throw HostAPIError(status: status, message: msg)
        }
        return json
    }

    /// Returns the login the token belongs to.
    public func verify() async throws -> String {
        let j = try await request("/user") as? [String: Any]
        let name = account.provider == .github ? j?["login"] : j?["username"]
        guard let name = name as? String else { throw HostAPIError(status: 0, message: "Unexpected response") }
        return name
    }

    public func organizations() async throws -> [HostOrg] {
        if account.provider == .github {
            let j = try await request("/user/orgs?per_page=100") as? [[String: Any]] ?? []
            return j.compactMap { ($0["login"] as? String).map { HostOrg(id: $0, name: $0) } }
        }
        let j = try await request("/groups?min_access_level=30&per_page=100") as? [[String: Any]] ?? []
        return j.compactMap { g in
            guard let id = g["id"] as? Int, let path = g["full_path"] as? String else { return nil }
            return HostOrg(id: String(id), name: path)
        }
    }

    /// Creates a repository under the user, or under `org` when given.
    public func createRepository(name: String, isPrivate: Bool, org: HostOrg? = nil) async throws -> CreatedRepo {
        if account.provider == .github {
            let path = org.map { "/orgs/\($0.id)/repos" } ?? "/user/repos"
            let j = try await request(path, method: "POST", body: ["name": name, "private": isPrivate]) as? [String: Any]
            guard let clone = j?["clone_url"] as? String, let web = j?["html_url"] as? String else {
                throw HostAPIError(status: 0, message: "Unexpected response")
            }
            return CreatedRepo(cloneURL: clone, webURL: web)
        }
        var body: [String: Any] = ["name": name, "visibility": isPrivate ? "private" : "public"]
        if let org { body["namespace_id"] = Int(org.id) }
        let j = try await request("/projects", method: "POST", body: body) as? [String: Any]
        guard let clone = j?["http_url_to_repo"] as? String, let web = j?["web_url"] as? String else {
            throw HostAPIError(status: 0, message: "Unexpected response")
        }
        return CreatedRepo(cloneURL: clone, webURL: web)
    }

    /// True if the token can push to `owner/repo` (GitHub) or the project path (GitLab).
    public func canPush(repoPath: String) async throws -> Bool {
        if account.provider == .github {
            let j = try await request("/repos/\(repoPath)") as? [String: Any]
            return ((j?["permissions"] as? [String: Any])?["push"] as? Bool) ?? false
        }
        let enc = repoPath.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? repoPath
        let j = try await request("/projects/\(enc)") as? [String: Any]
        let perms = j?["permissions"] as? [String: Any]
        let levels = [(perms?["project_access"] as? [String: Any])?["access_level"] as? Int,
                      (perms?["group_access"] as? [String: Any])?["access_level"] as? Int].compactMap { $0 }
        return (levels.max() ?? 0) >= 30
    }
}

/// `https://host/owner/repo(.git)` or `git@host:owner/repo.git` → (host, "owner/repo").
public enum RemoteURL {
    public static func parse(_ url: String) -> (host: String, path: String)? {
        var s = url.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("git@") || s.contains("@") && !s.contains("://") {
            guard let at = s.firstIndex(of: "@"), let colon = s.firstIndex(of: ":") else { return nil }
            let host = String(s[s.index(after: at)..<colon]), path = String(s[s.index(after: colon)...])
            return (host.lowercased(), path.replacingOccurrences(of: ".git", with: ""))
        }
        if s.hasPrefix("ssh://") || s.hasPrefix("https://") || s.hasPrefix("http://") {
            guard let u = URL(string: s), let host = u.host else { return nil }
            s = u.path
            if s.hasPrefix("/") { s.removeFirst() }
            if s.hasSuffix(".git") { s.removeLast(4) }
            return (host.lowercased(), s)
        }
        return nil
    }
}
