import Foundation
import MeowGitCore
import Observation

@Observable
@MainActor
final class RepoStore {
    enum Tab: Hashable { case history, changes }

    private(set) var client: GitClient?
    private(set) var info: RepoInfo?
    private(set) var commits: [CommitInfo] = []
    private(set) var graph: [GraphRow] = []
    private(set) var branches: [BranchInfo] = []
    private(set) var tags: [TagInfo] = []
    private(set) var stashes: [StashEntry] = []
    private(set) var status: [FileStatus] = []
    private(set) var diffs: [FileDiff] = []

    var tab: Tab = .history
    var selectedCommitId: String?
    var selectedFile: FileStatus?
    var commitMessage = ""
    var showOpenPanel = false
    var isBusy = false
    var errorMessage: String?
    private(set) var recents: [String] = UserDefaults.standard.stringArray(forKey: "recentRepos") ?? []

    var stagedFiles: [FileStatus] { status.filter { $0.staged != nil } }
    var unstagedFiles: [FileStatus] { status.filter { $0.unstaged != nil } }
    var selectedCommit: CommitInfo? { commits.first { $0.id == selectedCommitId } }

    // MARK: Lifecycle

    func open(path: String) async {
        await run {
            let (client, info) = try await GitClient.open(path: path)
            self.client = client
            self.info = info
            self.selectedCommitId = nil
            self.selectedFile = nil
            self.diffs = []
            self.remember(info.path)
            try await self.reload()
        }
    }

    func refresh() async { await run { try await self.reload() } }

    private func reload() async throws {
        guard let client else { return }
        async let i = client.info()
        async let c = client.log()
        async let b = client.branches()
        async let t = client.tags()
        async let s = client.stashList()
        async let st = client.status()
        let (info, commits, branches, tags, stashes, status) = try await (i, c, b, t, s, st)
        self.info = info
        self.commits = commits
        self.graph = GraphLayout.build(commits)
        self.branches = branches
        self.tags = tags
        self.stashes = stashes
        self.status = status
        if let sel = selectedFile, let fresh = status.first(where: { $0.path == sel.path }) {
            await loadDiff(for: fresh)
        } else {
            selectedFile = nil
            if tab == .changes { diffs = [] }
        }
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

    // MARK: Actions

    func stage(_ f: FileStatus) async { await mutate { try await $0.stage(f.path) } }
    func unstage(_ f: FileStatus) async { await mutate { try await $0.unstage(f.path) } }
    func stageAll() async { await mutate { try await $0.stageAll() } }
    func discard(_ f: FileStatus) async { await mutate { try await $0.discard(f.path) } }

    func commit(amend: Bool = false) async {
        let msg = commitMessage
        await mutate { try await $0.commit(message: msg, amend: amend) }
        if errorMessage == nil { commitMessage = "" }
    }

    func checkout(_ b: BranchInfo) async {
        guard b.kind == .local else { return }
        await mutate { try await $0.checkout(b.name) }
    }
    func createBranch(_ name: String) async {
        await mutate { try await $0.createBranch(name); try await $0.checkout(name) }
    }
    func deleteBranch(_ b: BranchInfo) async { await mutate { try await $0.deleteBranch(b.name) } }
    func merge(_ b: BranchInfo) async { await mutate { try await $0.merge(b.name) } }
    func cherryPick(_ c: CommitInfo) async { await mutate { try await $0.cherryPick(c.id) } }
    func revert(_ c: CommitInfo) async { await mutate { try await $0.revert(c.id) } }
    func createTag(_ name: String, at c: CommitInfo) async { await mutate { try await $0.createTag(name, at: c.id) } }
    func stashSave() async { await mutate { try await $0.stashSave() } }
    func stashPop(_ s: StashEntry) async { await mutate { try await $0.stashPop(s.index) } }
    func stashDrop(_ s: StashEntry) async { await mutate { try await $0.stashDrop(s.index) } }
    func fetch() async { await mutate { try await $0.fetch() } }

    func pull() async {
        guard let branch = info?.headBranch else { return }
        await mutate { c in
            let remote = try await c.branches().first { $0.name == branch }?.upstream?.split(separator: "/").first.map(String.init) ?? "origin"
            try await c.pull(remote: remote, branch: branch)
        }
    }

    func push(force: Bool = false) async {
        guard let branch = info?.headBranch else { return }
        await mutate { c in
            let remote = try await c.branches().first { $0.name == branch }?.upstream?.split(separator: "/").first.map(String.init) ?? "origin"
            try await c.push(remote: remote, branch: branch, force: force)
        }
    }

    // MARK: Plumbing

    private func mutate(_ op: @escaping @Sendable (GitClient) async throws -> some Any) async {
        guard let client else { return }
        await run {
            _ = try await op(client)
            try await self.reload()
        }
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
