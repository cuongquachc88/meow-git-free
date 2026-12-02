import Foundation
import MeowGitCore
import Observation

struct RefLabel: Hashable {
    enum Kind { case head, local, remote, tag }
    let name: String
    let kind: Kind
}

enum Sheet: Identifiable {
    case clone, config, remotes, submodules, conflicts, switcher, shortcuts, publish
    var id: Self { self }
}

@Observable
@MainActor
final class RepoStore {
    enum Tab: Hashable { case history, changes, files }

    private(set) var client: GitClient?
    private(set) var info: RepoInfo?
    private(set) var commits: [CommitInfo] = []
    private(set) var graph: [GraphRow] = []
    private(set) var branches: [BranchInfo] = []
    private(set) var remotes: [RemoteInfo] = []
    private(set) var tags: [TagInfo] = []
    private(set) var stashes: [StashEntry] = []
    private(set) var status: [FileStatus] = []
    private(set) var conflicts: [ConflictFile] = []
    private(set) var submodules: [SubmoduleInfo] = []
    private(set) var diffs: [FileDiff] = []
    private(set) var refsByCommit: [String: [RefLabel]] = [:]

    // Files tab
    private(set) var tree: [TreeEntry] = []
    private(set) var blob: BlobContent?
    private(set) var blame: [BlameLine] = []

    var tab: Tab = .history
    /// Right-hand commit/diff pane in History; hidden temporarily to give the list the full width.
    var showDetailPane = true
    /// Bumped whenever accounts change so views re-read `AccountStore`.
    var accountsRevision = 0
    var sheet: Sheet?
    var selectedCommitId: String?
    var selectedFile: FileStatus?
    var selectedTreePath: String?
    var showBlame = false
    var commitMessage = ""
    var amend = false { didSet { if amend { prefillAmend() } } }
    var historyFilter = ""
    var showOpenPanel = false
    var isBusy = false
    var errorMessage: String?
    private(set) var recents: [String] = UserDefaults.standard.stringArray(forKey: "recentRepos") ?? []
    private var watcher: FSWatcher?

    var stagedFiles: [FileStatus] { status.filter { $0.staged != nil } }
    var unstagedFiles: [FileStatus] { status.filter { $0.unstaged != nil } }
    var selectedCommit: CommitInfo? { commits.first { $0.id == selectedCommitId } }
    var state: String { info?.state ?? "clean" }
    var localBranches: [BranchInfo] { branches.filter { $0.kind == .local } }
    var remoteBranches: [BranchInfo] { branches.filter { $0.kind == .remote } }

    var filteredGraph: [GraphRow] {
        let q = historyFilter.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return graph }
        return graph.filter {
            $0.commit.summary.lowercased().contains(q) || $0.commit.authorName.lowercased().contains(q)
                || $0.commit.id.hasPrefix(q)
        }
    }

    // MARK: Lifecycle

    func open(path: String) async {
        await run {
            let (client, info) = try await GitClient.open(path: path)
            self.client = client
            self.info = info
            self.selectedCommitId = nil
            self.selectedFile = nil
            self.selectedTreePath = nil
            self.blob = nil; self.blame = []; self.diffs = []
            self.remember(info.path)
            self.watch(info.path)
            try await self.reload()
        }
    }

    func removeRecent(_ path: String) {
        recents.removeAll { $0 == path }
        UserDefaults.standard.set(recents, forKey: "recentRepos")
    }
    func clearRecents() {
        recents = []
        UserDefaults.standard.set(recents, forKey: "recentRepos")
    }

    func close() {
        client = nil; info = nil; watcher = nil
        commits = []; graph = []; branches = []; tags = []; stashes = []; status = []; diffs = []
    }

    func refresh() async { await run(showBusy: false) { try await self.reload() } }

    private func watch(_ path: String) {
        watcher = FSWatcher(path: path) { [weak self] in
            guard let self, !self.isBusy else { return }
            Task { await self.refresh() }
        }
    }

    private func reload() async throws {
        guard let client else { return }
        async let i = client.info()
        async let c = client.log()
        async let b = client.branches()
        async let r = client.remotes()
        async let t = client.tags()
        async let s = client.stashList()
        async let st = client.status()
        async let sm = client.submodules()
        async let tr = client.tree()
        let (info, commits, branches, remotes, tags, stashes, status) = try await (i, c, b, r, t, s, st)
        self.info = info
        self.commits = commits
        self.graph = GraphLayout.build(commits)
        self.branches = branches
        self.remotes = remotes
        self.tags = tags
        self.stashes = stashes
        self.status = status
        self.submodules = (try? await sm) ?? []
        self.tree = (try? await tr) ?? []
        self.refsByCommit = Self.labels(branches: branches, tags: tags, head: info.headBranch)

        if info.state != "clean" || status.contains(where: { $0.unstaged == .conflicted }) {
            conflicts = (try? await client.conflicts()) ?? []
            if commitMessage.isEmpty, let pending = try? await client.pendingMessage() { commitMessage = pending }
        } else {
            conflicts = []
        }

        if let sel = selectedFile, let fresh = status.first(where: { $0.path == sel.path }) {
            await loadDiff(for: fresh)
        } else if selectedFile != nil {
            selectedFile = nil
            if tab == .changes { diffs = [] }
        }
    }

    private static func labels(branches: [BranchInfo], tags: [TagInfo], head: String?) -> [String: [RefLabel]] {
        var map: [String: [RefLabel]] = [:]
        for b in branches {
            guard let tip = b.tipId else { continue }
            let kind: RefLabel.Kind = b.kind == .remote ? .remote : (b.isHead ? .head : .local)
            map[tip, default: []].append(RefLabel(name: b.name, kind: kind))
        }
        for t in tags { map[t.targetId, default: []].append(RefLabel(name: t.name, kind: .tag)) }
        let order: [RefLabel.Kind: Int] = [.head: 0, .local: 1, .remote: 2, .tag: 3]
        return map.mapValues { $0.sorted { order[$0.kind]! < order[$1.kind]! } }
    }

    // MARK: Selection

    func select(commit id: String?) async {
        selectedCommitId = id
        guard let client, let id else { diffs = []; return }
        await run(showBusy: false) { self.diffs = try await client.diffCommit(id) }
    }

    func select(file: FileStatus?) async {
        selectedFile = file
        guard let file else { diffs = []; return }
        await loadDiff(for: file)
    }

    func select(treePath: String?) async {
        selectedTreePath = treePath
        blob = nil; blame = []
        guard let client, let path = treePath, tree.first(where: { $0.path == path })?.isDirectory == false else { return }
        await run(showBusy: false) {
            self.blob = try await client.blob(path: path)
            if self.showBlame { self.blame = try await client.blame(path: path) }
        }
    }

    func toggleBlame(_ on: Bool) async {
        showBlame = on
        await select(treePath: selectedTreePath)
    }

    private func loadDiff(for file: FileStatus) async {
        guard let client else { return }
        selectedFile = file
        await run(showBusy: false) {
            if file.unstaged == .untracked {
                self.diffs = [Self.syntheticDiff(forUntracked: file.path, in: client.path)]
            } else if file.unstaged != nil {
                self.diffs = try await client.diffWorkdir(file: file.path)
            } else {
                self.diffs = try await client.diffStaged(file: file.path)
            }
        }
    }

    private static func syntheticDiff(forUntracked path: String, in root: String) -> FileDiff {
        guard let data = FileManager.default.contents(atPath: root + "/" + path),
              let text = String(data: data, encoding: .utf8) else {
            return FileDiff(oldPath: nil, newPath: path, hunks: [], isBinary: true)
        }
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false).dropLast(text.hasSuffix("\n") ? 1 : 0)
        let diffLines = lines.enumerated().map {
            DiffLine(origin: .addition, content: String($1), oldLineno: nil, newLineno: $0 + 1)
        }
        return FileDiff(oldPath: nil, newPath: path,
                        hunks: [DiffHunk(header: "@@ -0,0 +1,\(diffLines.count) @@ new file", lines: diffLines)],
                        isBinary: false)
    }

    // MARK: Repo-level actions

    func clone(url: String, into parent: String) async {
        let name = url.split(separator: "/").last.map { String($0).replacingOccurrences(of: ".git", with: "") } ?? "repo"
        let dest = parent + "/" + name
        await run {
            _ = try await GitClient.clone(url: url, to: dest)
            await self.open(path: dest)
        }
    }

    func initRepo(at path: String) async {
        await run {
            _ = try await GitClient.initRepo(path: path)
            await self.open(path: path)
        }
    }

    // MARK: Working tree

    func stage(_ f: FileStatus) async { await mutate { try await $0.stage(f.path) } }
    func unstage(_ f: FileStatus) async { await mutate { try await $0.unstage(f.path) } }
    func stageAll() async { await mutate { try await $0.stageAll() } }
    func discard(_ f: FileStatus) async { await mutate { try await $0.discard(f.path) } }

    func commit() async {
        let msg = commitMessage, amend = amend
        // Amending a commit that is already on the remote rewrites published history.
        let headBranch = info?.headBranch
        let published = amend && branches.contains { $0.kind == .local && $0.name == headBranch && $0.upstream != nil && ($0.ahead ?? 0) == 0 }
        await mutate(notify: amend ? "Amended last commit" : "Committed") { try await $0.commit(message: msg, amend: amend) }
        if errorMessage == nil {
            commitMessage = ""; self.amend = false
            if published { notify("Amended — the old commit is on the remote, use Force push with lease to update it") }
        }
    }

    // MARK: Rewrite history

    /// True when `commit` is already on the branch's upstream (rewriting it means the remote needs a force push).
    func isPublished(_ commit: CommitInfo) -> Bool {
        guard let b = branches.first(where: { $0.kind == .local && $0.name == info?.headBranch }), b.upstream != nil,
              let idx = commits.firstIndex(where: { $0.id == commit.id }) else { return false }
        return idx >= (b.ahead ?? 0)
    }

    private func rewriteNotice(_ base: String, published: Bool) {
        notify(published ? base + " — it was already pushed, use Force push with lease to update origin" : base)
    }

    func reword(_ commit: CommitInfo, message: String) async {
        let published = isPublished(commit)
        await mutate { try await $0.reword(commit.id, message: message) }
        if errorMessage == nil { rewriteNotice("Edited message of \(commit.shortId)", published: published) }
    }

    func fixup(into commit: CommitInfo) async {
        let published = isPublished(commit)
        await mutate { try await $0.fixup(into: commit.id) }
        if errorMessage == nil { rewriteNotice("Folded staged changes into \(commit.shortId)", published: published) }
    }

    /// Jump to Changes with the last commit's message loaded for amending.
    func startAmend() {
        tab = .changes
        amend = true
    }

    private func prefillAmend() {
        if commitMessage.isEmpty, let last = commits.first { commitMessage = last.message }
    }

    // MARK: Branches / refs

    func checkout(_ b: BranchInfo) async {
        if b.kind == .local {
            await mutate { try await $0.checkout(b.name) }
        } else {
            // origin/feature → local "feature" tracking it (reuse the local branch if it already exists)
            let local = b.name.split(separator: "/", maxSplits: 1).last.map(String.init) ?? b.name
            if localBranches.contains(where: { $0.name == local }) {
                await mutate { try await $0.checkout(local) }
            } else {
                await mutate { try await $0.trackRemoteBranch(b.name, as: local) }
            }
        }
    }
    func checkoutDetached(_ c: CommitInfo) async { await mutate { try await $0.checkoutDetached(c.id) } }
    func createBranch(_ name: String, at ref: String? = nil) async {
        await mutate { try await $0.createBranch(name, from: ref); try await $0.checkout(name) }
    }
    func deleteBranch(_ b: BranchInfo, force: Bool = false) async { await mutate { try await $0.deleteBranch(b.name, force: force) } }
    func renameBranch(_ b: BranchInfo, to name: String) async { await mutate { try await $0.renameBranch(b.name, to: name) } }
    func merge(_ b: BranchInfo) async { await mutate { try await $0.merge(b.name) } }
    func rebase(onto b: BranchInfo) async { await mutate { try await $0.rebase(onto: b.name) } }
    func cherryPick(_ c: CommitInfo) async { await mutate { try await $0.cherryPick(c.id) } }
    func revert(_ c: CommitInfo) async { await mutate { try await $0.revert(c.id) } }
    func reset(to c: CommitInfo, mode: String) async { await mutate { try await $0.reset(to: c.id, mode: mode) } }
    func createTag(_ name: String, message: String?, at c: CommitInfo) async {
        await mutate { try await $0.createTag(name, at: c.id, message: message) }
    }
    func deleteTag(_ t: TagInfo) async { await mutate { try await $0.deleteTag(t.name) } }

    func deleteRemoteBranch(_ b: BranchInfo) async {
        let parts = b.name.split(separator: "/", maxSplits: 1).map(String.init)
        guard parts.count == 2 else { return }
        await mutate { try await $0.deleteRemoteBranch(remote: parts[0], branch: parts[1]); try await $0.fetch(parts[0]) }
    }
    func pushTag(_ t: TagInfo) async {
        guard let remote = remotes.first?.name else { errorMessage = "No remote configured."; return }
        await mutate(notify: "Pushed tag \(t.name) to \(remote)") { try await $0.pushTag(remote: remote, tag: t.name) }
    }
    func deleteRemoteTag(_ t: TagInfo) async {
        guard let remote = remotes.first?.name else { errorMessage = "No remote configured."; return }
        await mutate(notify: "Deleted tag \(t.name) on \(remote)") { try await $0.deleteRemoteTag(remote: remote, tag: t.name) }
    }

    // MARK: Merge state

    func abortOperation() async {
        if state == "rebase" { await mutate { try await $0.rebaseAbort() } }
        else { await mutate { try await $0.abortMerge() } }
        commitMessage = ""
    }
    func continueRebase() async { await mutate { try await $0.rebaseContinue() } }
    func resolve(_ file: ConflictFile, with choice: ConflictChoice) async {
        await mutate { try await $0.resolve(file.path, with: choice) }
    }

    // MARK: Stash

    func stashSave() async { await mutate { try await $0.stashSave() } }
    func stashPop(_ s: StashEntry) async { await mutate { try await $0.stashPop(s.index) } }
    func stashDrop(_ s: StashEntry) async { await mutate { try await $0.stashDrop(s.index) } }

    // MARK: Remotes / sync

    func fetch() async { await mutate(notify: "Fetched all remotes") { try await $0.fetch() } }
    func addRemote(_ name: String, url: String) async { await mutate { try await $0.addRemote(name, url: url) } }
    func removeRemote(_ r: RemoteInfo) async { await mutate { try await $0.removeRemote(r.name) } }
    func setRemoteURL(_ r: RemoteInfo, url: String) async { await mutate { try await $0.setRemoteURL(r.name, url: url) } }
    func updateSubmodules() async { await mutate { try await $0.updateSubmodules() } }

    /// Pull/push talk to `origin`; only when there is none do we fall back to the first remote.
    private func upstreamRemote(of branch: String) async throws -> String {
        remotes.contains { $0.name == "origin" } ? "origin" : remotes.first?.name ?? "origin"
    }

    func pull() async {
        guard let branch = info?.headBranch else { return }
        await mutate(notify: "Pulled \(branch) from \(syncRemote)") { c in try await c.pull(remote: try await self.upstreamRemote(of: branch), branch: branch) }
    }

    // MARK: Accounts

    var accounts: [Account] { _ = accountsRevision; return AccountStore.shared.accounts }

    /// Host of the first remote (what the repo's account has to match).
    var remoteHost: String? { remotes.first.flatMap { RemoteURL.parse($0.url)?.host } }

    /// Account that will be used for the repo's remote, and whether its token is present.
    var activeAccount: Account? {
        _ = accountsRevision
        guard let path = info?.path else { return nil }
        if let a = AccountStore.shared.selectedAccount(forRepo: path) { return a }
        return remoteHost.flatMap { h in accounts.first { $0.host == h } }
    }
    /// HTTPS remote with no usable token (SSH remotes use the agent, so they never warn).
    var missingToken: Bool {
        _ = accountsRevision
        guard let r = remotes.first, r.url.hasPrefix("http"), let host = RemoteURL.parse(r.url)?.host else { return false }
        return AccountStore.shared.credential(host: host, repo: info?.path) == nil
    }
    func chooseAccount(_ a: Account?) {
        guard let path = info?.path else { return }
        AccountStore.shared.select(accountId: a?.id, forRepo: path)
        accountsRevision += 1
    }

    func publish(provider account: Account, name: String, isPrivate: Bool, org: HostOrg?) async {
        guard let token = AccountStore.shared.token(for: account)?.token else {
            errorMessage = "No token for \(account.label)."; return
        }
        isBusy = true; defer { isBusy = false }
        do {
            let repo = try await HostAPI(account: account, token: token).createRepository(name: name, isPrivate: isPrivate, org: org)
            chooseAccount(account)
            await addRemote("origin", url: repo.cloneURL)
            await push()
        } catch { errorMessage = error.localizedDescription }
    }

    enum ForcePush: Identifiable { case withLease, overwrite; var id: Self { self } }
    /// Set to ask the user to confirm a force push before it runs.
    var pendingForcePush: ForcePush?

    func forcePush(_ kind: ForcePush) async {
        guard let branch = info?.headBranch else { return }
        if remotes.isEmpty { sheet = .publish; return }
        switch kind {
        case .overwrite: await push(force: true)
        case .withLease:
            await mutate(notify: "Force pushed \(branch) to \(syncRemote) (with lease)") { c in try await c.pushForceWithLease(remote: try await self.upstreamRemote(of: branch), branch: branch) }
        }
    }

    func push(force: Bool = false) async {
        guard let branch = info?.headBranch else { return }
        if remotes.isEmpty { sheet = .publish; return }
        await mutate(notify: "\(force ? "Force pushed" : "Pushed") \(branch) to \(syncRemote)") { c in try await c.push(remote: try await self.upstreamRemote(of: branch), branch: branch, force: force) }
    }

    // MARK: Config

    func config(_ scope: ConfigScope) async -> [ConfigEntry] {
        // Global config doesn't need a repo; fall back to the home directory when none is open.
        let c = client ?? GitClient(path: NSHomeDirectory())
        return (try? await c.config(scope)) ?? []
    }
    func setConfig(_ scope: ConfigScope, key: String, value: String) async {
        let c = client ?? GitClient(path: NSHomeDirectory())
        await run { try await c.setConfig(scope, key: key, value: value) }
    }
    func unsetConfig(_ scope: ConfigScope, key: String) async {
        let c = client ?? GitClient(path: NSHomeDirectory())
        await run { try await c.unsetConfig(scope, key: key) }
    }

    // MARK: Plumbing

    struct Toast: Identifiable, Equatable { let id = UUID(); let message: String }
    /// Short confirmation shown after a successful action (push, pull, …); clears itself.
    var toast: Toast?

    func notify(_ message: String) {
        let t = Toast(message: message)
        toast = t
        Task { try? await Task.sleep(for: .seconds(3.5)); if toast == t { toast = nil } }
    }

    /// Remote that pull/push talk to.
    private var syncRemote: String { remotes.contains { $0.name == "origin" } ? "origin" : remotes.first?.name ?? "origin" }

    private func mutate(notify message: String? = nil, _ op: @escaping @Sendable (GitClient) async throws -> some Any) async {
        guard let client else { return }
        await run {
            _ = try await op(client)
            try await self.reload()
        }
        if errorMessage == nil, let message { notify(message) }
        if errorMessage != nil { try? await reload() }   // conflicts leave the repo mid-operation; show that state
        if !conflicts.isEmpty && sheet == nil && errorMessage != nil { tab = .changes }
    }

    private func run(showBusy: Bool = true, _ body: () async throws -> Void) async {
        if showBusy { isBusy = true }
        defer { if showBusy { isBusy = false } }
        do { try await body(); errorMessage = nil }
        catch { errorMessage = error.localizedDescription }
    }

    private func remember(_ path: String) {
        recents = ([path] + recents.filter { $0 != path }).prefix(10).map { $0 }
        UserDefaults.standard.set(recents, forKey: "recentRepos")
    }
}
