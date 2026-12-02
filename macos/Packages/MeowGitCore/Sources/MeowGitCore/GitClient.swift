import Foundation

/// Async facade over the git CLI for one repository. All calls run off the main thread.
public struct GitClient: Sendable {
    public let path: String
    /// Looks up an HTTPS token for a host. Defaults to `AccountStore` (chosen account for the repo, then the host's account).
    public let credentials: CredentialProvider

    public init(path: String, credentials: CredentialProvider? = nil) {
        self.path = path
        self.credentials = credentials ?? AccountStore.shared.provider(forRepo: path)
    }

    /// Runs a libgit2 read on a background thread with the repo opened for the call's duration.
    private func read<T: Sendable>(_ body: @escaping @Sendable (Git2.Repo) throws -> T) async throws -> T {
        let path = self.path
        return try await Task.detached(priority: .userInitiated) { try Git2.withRepo(path, body) }.value
    }

    // MARK: Repo

    public static func open(path: String) async throws -> (GitClient, RepoInfo) {
        let info = try await Task.detached(priority: .userInitiated) {
            try Git2.withRepo(path) { Git2.info($0, path: path) }
        }.value
        return (GitClient(path: info.path), info)
    }

    public static func initRepo(path: String, bare: Bool = false) async throws -> GitClient {
        try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
        try await Task.detached { try Git2.initRepo(path: path, bare: bare) }.value
        return GitClient(path: path)
    }

    public static func clone(url: String, to path: String,
                             credentials: CredentialProvider? = nil) async throws -> GitClient {
        let creds = credentials ?? AccountStore.shared.provider(forRepo: nil)
        try await Task.detached { try Git2.clone(url: url, to: path, credentials: creds) }.value
        return GitClient(path: path, credentials: credentials)
    }

    public func info() async throws -> RepoInfo {
        let path = self.path
        return try await read { Git2.info($0, path: path) }
    }

    // MARK: History

    public func log(max: Int = 1000) async throws -> [CommitInfo] {
        try await read { try Git2.log($0, max: max) }
    }

    public func commit(_ id: String) async throws -> CommitInfo? {
        try await read { try Git2.commit($0, id) }
    }

    public func cherryPick(_ id: String) async throws { try await read { try Git2.cherryPick($0, id) } }
    public func revert(_ id: String) async throws { try await read { try Git2.revert($0, id) } }

    // MARK: Branches

    public func branches() async throws -> [BranchInfo] {
        try await read { try Git2.branches($0) }
    }

    public func createBranch(_ name: String, from ref: String? = nil) async throws {
        try await read { try Git2.createBranch($0, name, from: ref) }
    }
    public func checkout(_ name: String) async throws { try await read { try Git2.checkout($0, branch: name) } }
    public func deleteBranch(_ name: String, force: Bool = false) async throws {
        try await read { try Git2.deleteBranch($0, name, force: force) }
    }
    public func renameBranch(_ old: String, to new: String) async throws {
        try await read { try Git2.renameBranch($0, old, to: new) }
    }

    // MARK: Staging & commit

    public func status() async throws -> [FileStatus] {
        try await read { try Git2.status($0) }
    }
    public func stage(_ file: String) async throws { try await read { try Git2.stage($0, file: file) } }
    public func stageAll() async throws { try await read { try Git2.stageAll($0) } }
    public func unstage(_ file: String) async throws { try await read { try Git2.unstage($0, file: file) } }
    public func discard(_ file: String) async throws { try await read { try Git2.discard($0, file: file) } }

    @discardableResult
    public func commit(message: String, amend: Bool = false) async throws -> String {
        try await read { try Git2.commit($0, message: message, amend: amend) }
    }

    // MARK: Stash

    public func stashList() async throws -> [StashEntry] { try await read { try Git2.stashes($0) } }
    public func stashSave(message: String? = nil) async throws { try await read { try Git2.stashSave($0, message: message) } }
    public func stashPop(_ index: Int) async throws { try await read { try Git2.stashPop($0, index) } }
    public func stashDrop(_ index: Int) async throws { try await read { try Git2.stashDrop($0, index) } }

    // MARK: Diff

    public func diffWorkdir(file: String? = nil) async throws -> [FileDiff] {
        try await read { try Git2.diff($0, .workdir, file: file) }
    }
    public func diffStaged(file: String? = nil) async throws -> [FileDiff] {
        try await read { try Git2.diff($0, .staged, file: file) }
    }
    public func diffCommit(_ id: String) async throws -> [FileDiff] {
        try await read { try Git2.diff($0, .commit(id), file: nil) }
    }

    // MARK: Remotes

    public func remotes() async throws -> [RemoteInfo] { try await read { try Git2.remotes($0) } }
    public func addRemote(_ name: String, url: String) async throws { try await read { try Git2.addRemote($0, name, url: url) } }
    public func removeRemote(_ name: String) async throws { try await read { try Git2.removeRemote($0, name) } }
    /// Fetches one remote, or every remote when `remote` is nil.
    public func fetch(_ remote: String? = nil) async throws {
        let creds = credentials
        try await read { try Git2.fetch($0, remote: remote, credentials: creds) }
    }
    public func pull(remote: String, branch: String) async throws {
        try await fetch(remote)
        try await merge("\(remote)/\(branch)")
    }
    public func push(remote: String, branch: String, force: Bool = false) async throws {
        let creds = credentials
        try await read { try Git2.push($0, remote: remote, branch: branch, force: force, credentials: creds) }
    }

    // MARK: Tags

    public func tags() async throws -> [TagInfo] { try await read { try Git2.tags($0) } }
    public func createTag(_ name: String, at ref: String = "HEAD", message: String? = nil) async throws {
        try await read { try Git2.createTag($0, name, at: ref, message: message) }
    }
    public func deleteTag(_ name: String) async throws { try await read { try Git2.deleteTag($0, name) } }

    // MARK: Merge

    public func merge(_ branch: String) async throws { try await read { try Git2.merge($0, branch) } }
    public func abortMerge() async throws { try await read { try Git2.abortMerge($0) } }
    public func reset(to ref: String, mode: String = "mixed") async throws {
        try await read { try Git2.reset($0, to: ref, mode: mode) }
    }

    // MARK: Config

    /// Global config needs no repository, so it works even when `path` isn't one.
    private func config<T: Sendable>(_ scope: ConfigScope, _ body: @escaping @Sendable (Git2.Repo?) throws -> T) async throws -> T {
        if scope == .global { return try await Task.detached { try Git2.withoutRepo(body) }.value }
        return try await read { try body($0) }
    }

    public func config(_ scope: ConfigScope) async throws -> [ConfigEntry] {
        try await config(scope) { try Git2.configList($0, scope) }
    }
    public func setConfig(_ scope: ConfigScope, key: String, value: String) async throws {
        try await config(scope) { try Git2.configSet($0, scope, key: key, value: value) }
    }
    public func unsetConfig(_ scope: ConfigScope, key: String) async throws {
        try await config(scope) { try Git2.configUnset($0, scope, key: key) }
    }

    // MARK: Conflicts

    public func conflicts() async throws -> [ConflictFile] { try await read { try Git2.conflicts($0) } }
    public func resolve(_ file: String, with choice: ConflictChoice) async throws {
        try await read { try Git2.resolve($0, file: file, choice: choice) }
    }

    // MARK: Files / blame / submodules

    public func tree(ref: String = "HEAD") async throws -> [TreeEntry] { try await read { try Git2.tree($0, ref: ref) } }
    public func blob(ref: String = "HEAD", path: String) async throws -> BlobContent {
        try await read { try Git2.blob($0, ref: ref, path: path) }
    }
    public func blame(path: String) async throws -> [BlameLine] { try await read { try Git2.blame($0, path: path) } }
    public func submodules() async throws -> [SubmoduleInfo] { try await read { try Git2.submodules($0) } }
    public func updateSubmodules() async throws { try await read { try Git2.updateSubmodules($0) } }

    // MARK: Rebase / refs

    public func rebase(onto upstream: String) async throws { try await read { try Git2.rebase($0, onto: upstream) } }
    public func rebaseContinue() async throws { try await read { try Git2.rebaseContinue($0) } }
    public func rebaseAbort() async throws { try await read { try Git2.rebaseAbort($0) } }
    public func checkoutDetached(_ spec: String) async throws { try await read { try Git2.checkoutDetached($0, spec) } }
    public func trackRemoteBranch(_ remoteBranch: String, as local: String) async throws {
        try await read { try Git2.trackRemoteBranch($0, remoteBranch: remoteBranch, localName: local) }
    }
    public func setRemoteURL(_ name: String, url: String) async throws { try await read { try Git2.setRemoteURL($0, name, url: url) } }

    // MARK: Remote refs

    /// Force push only if the remote branch hasn't moved since your last fetch.
    public func pushForceWithLease(remote: String, branch: String) async throws {
        let creds = credentials
        try await read { try Git2.pushForceWithLease($0, remote: remote, branch: branch, credentials: creds) }
    }

    /// Edit the message of any commit on the current branch (rewrites it and the commits above it).
    public func reword(_ commit: String, message: String) async throws {
        try await read { try Git2.reword($0, commit: commit, message: message) }
    }

    /// Fold the staged changes into an earlier commit of the current branch.
    public func fixup(into commit: String) async throws {
        try await read { try Git2.fixup($0, into: commit) }
    }

    public func pushTag(remote: String, tag: String) async throws {
        let creds = credentials
        try await read { try Git2.pushRefspecs($0, remote: remote, specs: ["refs/tags/\(tag):refs/tags/\(tag)"], credentials: creds) }
    }
    public func deleteRemoteTag(remote: String, tag: String) async throws {
        let creds = credentials
        try await read { try Git2.pushRefspecs($0, remote: remote, specs: [":refs/tags/\(tag)"], credentials: creds) }
    }
    /// Pushes history up to `sha` to the remote branch (a partial push; later commits stay local).
    public func pushCommit(_ sha: String, remote: String, branch: String) async throws {
        let creds = credentials
        try await read { try Git2.pushRefspecs($0, remote: remote, specs: ["\(sha):refs/heads/\(branch)"], credentials: creds) }
    }

    public func deleteRemoteBranch(remote: String, branch: String) async throws {
        let creds = credentials
        try await read { try Git2.pushRefspecs($0, remote: remote, specs: [":refs/heads/\(branch)"], credentials: creds) }
    }

    public func pendingMessage() async throws -> String? { try await read { Git2.pendingMessage($0) } }
}
