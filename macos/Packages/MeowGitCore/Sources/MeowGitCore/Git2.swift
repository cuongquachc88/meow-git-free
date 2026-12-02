import Foundation
import libgit2

/// Thin, synchronous libgit2 helpers. Everything here must be called off the main thread.
enum Git2 {
    typealias Repo = OpaquePointer

    private static let initialised: Bool = { git_libgit2_init() >= 0 }()

    // MARK: Errors / lifetime

    static func lastError(_ rc: Int32, _ what: String) -> GitError {
        let msg = git_error_last().map { String(cString: $0.pointee.message) } ?? "libgit2 error \(rc)"
        return GitError(args: [what], exitCode: rc, stderr: msg)
    }

    @discardableResult
    static func check(_ rc: Int32, _ what: String) throws -> Int32 {
        if rc < 0 { throw lastError(rc, what) }
        return rc
    }

    static func withRepo<T>(_ path: String, _ body: (Repo) throws -> T) throws -> T {
        _ = initialised
        var repo: Repo?
        try check(git_repository_open_ext(&repo, path, 0, nil), "open")
        defer { git_repository_free(repo) }
        return try body(repo!)
    }

    static func withoutRepo<T>(_ body: (Repo?) throws -> T) throws -> T {
        _ = initialised
        return try body(nil)
    }

    static func oidString(_ oid: UnsafePointer<git_oid>) -> String {
        var buf = [CChar](repeating: 0, count: 41)
        git_oid_tostr(&buf, 41, oid)
        return String(cString: buf)
    }

    private static func str(_ p: UnsafePointer<CChar>?) -> String { p.map { String(cString: $0) } ?? "" }

    // MARK: Repo

    static func info(_ repo: Repo, path: String) -> RepoInfo {
        let workdir = git_repository_workdir(repo).map { String(cString: $0) } ?? path
        let root = workdir.count > 1 && workdir.hasSuffix("/") ? String(workdir.dropLast()) : workdir

        var head: String?
        var ref: OpaquePointer?
        if git_repository_head(&ref, repo) == 0 {
            if git_reference_is_branch(ref) == 1 {
                var n: UnsafePointer<CChar>?
                if git_branch_name(&n, ref) == 0 { head = str(n) }
            }
            git_reference_free(ref)
        } else if git_reference_lookup(&ref, repo, "HEAD") == 0 {   // unborn branch
            if let t = git_reference_symbolic_target(ref) {
                let s = String(cString: t)
                if s.hasPrefix("refs/heads/") { head = String(s.dropFirst("refs/heads/".count)) }
            }
            git_reference_free(ref)
        }

        let state: String
        switch git_repository_state(repo) {
        case 0: state = "clean"
        case 1: state = "merge"
        case 2, 3: state = "revert"
        case 4, 5: state = "cherry-pick"
        case 6: state = "bisect"
        case 7, 8, 9: state = "rebase"
        default: state = "other"
        }
        return RepoInfo(path: root, name: URL(fileURLWithPath: root).lastPathComponent,
                        headBranch: head, isBare: git_repository_is_bare(repo) == 1, state: state)
    }

    // MARK: Commits

    private static func commitInfo(_ c: OpaquePointer) -> CommitInfo {
        let author = git_commit_author(c)!.pointee
        let committer = git_commit_committer(c)!.pointee
        let parents = (0..<git_commit_parentcount(c)).compactMap { i in
            git_commit_parent_id(c, i).map(oidString)
        }
        return CommitInfo(
            id: oidString(git_commit_id(c)),
            message: str(git_commit_message(c)).trimmingCharacters(in: .whitespacesAndNewlines),
            summary: str(git_commit_summary(c)),
            authorName: str(author.name), authorEmail: str(author.email),
            authorTime: Date(timeIntervalSince1970: TimeInterval(author.when.time)),
            committerName: str(committer.name), committerEmail: str(committer.email),
            committerTime: Date(timeIntervalSince1970: TimeInterval(committer.when.time)),
            parentIds: parents)
    }

    static func log(_ repo: Repo, max: Int) throws -> [CommitInfo] {
        var walk: OpaquePointer?
        try check(git_revwalk_new(&walk, repo), "log")
        defer { git_revwalk_free(walk) }
        git_revwalk_sorting(walk, GIT_SORT_TOPOLOGICAL.rawValue | GIT_SORT_TIME.rawValue)
        if git_repository_head_unborn(repo) == 1 { return [] }   // libgit2 reports a bare GIT_ERROR here
        try check(git_revwalk_push_head(walk), "log")

        var out: [CommitInfo] = []
        var oid = git_oid()
        while out.count < max, git_revwalk_next(&oid, walk) == 0 {
            var commit: OpaquePointer?
            try check(git_commit_lookup(&commit, repo, &oid), "log")
            out.append(commitInfo(commit!))
            git_commit_free(commit)
        }
        return out
    }

    static func peelCommit(_ repo: Repo, _ spec: String) throws -> OpaquePointer {
        var obj: OpaquePointer?
        try check(git_revparse_single(&obj, repo, spec), "rev-parse \(spec)")
        defer { git_object_free(obj) }
        var commit: OpaquePointer?
        try check(git_object_peel(&commit, obj, GIT_OBJECT_COMMIT), "peel \(spec)")
        return commit!
    }

    static func commit(_ repo: Repo, _ spec: String) throws -> CommitInfo {
        let c = try peelCommit(repo, spec)
        defer { git_commit_free(c) }
        return commitInfo(c)
    }

    // MARK: Branches

    static func branches(_ repo: Repo) throws -> [BranchInfo] {
        var iter: OpaquePointer?
        try check(git_branch_iterator_new(&iter, repo, GIT_BRANCH_ALL), "branch")
        defer { git_branch_iterator_free(iter) }

        var out: [BranchInfo] = []
        var ref: OpaquePointer?
        var type = GIT_BRANCH_LOCAL
        while git_branch_next(&ref, &type, iter) == 0 {
            defer { git_reference_free(ref) }
            var n: UnsafePointer<CChar>?
            guard git_branch_name(&n, ref) == 0 else { continue }
            let name = str(n)
            let isRemote = type == GIT_BRANCH_REMOTE
            if isRemote && name.hasSuffix("/HEAD") { continue }

            var resolved: OpaquePointer?
            try check(git_reference_resolve(&resolved, ref), "branch")
            defer { git_reference_free(resolved) }
            let tip = git_reference_target(resolved)

            var upstreamName: String?, ahead: Int?, behind: Int?
            if !isRemote {
                var up: OpaquePointer?
                if git_branch_upstream(&up, ref) == 0 {
                    defer { git_reference_free(up) }
                    var un: UnsafePointer<CChar>?
                    if git_branch_name(&un, up) == 0 { upstreamName = str(un) }
                    if let tip, let upOid = git_reference_target(up) {
                        var a = 0, b = 0
                        if git_graph_ahead_behind(&a, &b, repo, tip, upOid) == 0 { ahead = a; behind = b }
                    }
                }
            }
            out.append(BranchInfo(name: name, isHead: !isRemote && git_branch_is_head(ref) == 1,
                                  kind: isRemote ? .remote : .local, upstream: upstreamName,
                                  tipId: tip.map(oidString), ahead: ahead, behind: behind))
        }
        return out
    }

    // MARK: Status

    static func status(_ repo: Repo) throws -> [FileStatus] {
        var opts = git_status_options()
        try check(git_status_options_init(&opts, UInt32(GIT_STATUS_OPTIONS_VERSION)), "status")
        opts.show = GIT_STATUS_SHOW_INDEX_AND_WORKDIR
        opts.flags = GIT_STATUS_OPT_INCLUDE_UNTRACKED.rawValue | GIT_STATUS_OPT_RECURSE_UNTRACKED_DIRS.rawValue
            | GIT_STATUS_OPT_RENAMES_HEAD_TO_INDEX.rawValue | GIT_STATUS_OPT_SORT_CASE_SENSITIVELY.rawValue

        var list: OpaquePointer?
        try check(git_status_list_new(&list, repo, &opts), "status")
        defer { git_status_list_free(list) }

        func has(_ s: UInt32, _ f: git_status_t) -> Bool { s & f.rawValue != 0 }

        return (0..<git_status_list_entrycount(list)).compactMap { i in
            guard let e = git_status_byindex(list, i)?.pointee else { return nil }
            let s = e.status.rawValue
            if has(s, GIT_STATUS_IGNORED) { return nil }

            let h2i = e.head_to_index?.pointee, i2w = e.index_to_workdir?.pointee
            let path = str(i2w?.new_file.path ?? h2i?.new_file.path)
            let original = h2i.flatMap { has(s, GIT_STATUS_INDEX_RENAMED) ? str($0.old_file.path) : nil }

            if has(s, GIT_STATUS_CONFLICTED) { return FileStatus(path: path, unstaged: .conflicted) }
            var staged: ChangeKind?, unstaged: ChangeKind?
            if has(s, GIT_STATUS_INDEX_NEW) { staged = .added }
            else if has(s, GIT_STATUS_INDEX_MODIFIED) { staged = .modified }
            else if has(s, GIT_STATUS_INDEX_DELETED) { staged = .deleted }
            else if has(s, GIT_STATUS_INDEX_RENAMED) { staged = .renamed }
            else if has(s, GIT_STATUS_INDEX_TYPECHANGE) { staged = .typeChanged }
            if has(s, GIT_STATUS_WT_NEW) { unstaged = .untracked }
            else if has(s, GIT_STATUS_WT_MODIFIED) { unstaged = .modified }
            else if has(s, GIT_STATUS_WT_DELETED) { unstaged = .deleted }
            else if has(s, GIT_STATUS_WT_RENAMED) { unstaged = .renamed }
            else if has(s, GIT_STATUS_WT_TYPECHANGE) { unstaged = .typeChanged }
            if staged == nil && unstaged == nil { return nil }
            return FileStatus(path: path, originalPath: original, staged: staged, unstaged: unstaged)
        }
    }

    // MARK: Diff

    enum DiffSource { case workdir, staged, commit(String) }

    static func diff(_ repo: Repo, _ source: DiffSource, file: String?) throws -> [FileDiff] {
        var opts = git_diff_options()
        try check(git_diff_options_init(&opts, UInt32(GIT_DIFF_OPTIONS_VERSION)), "diff")

        var diff: OpaquePointer?
        switch source {
        case .workdir:
            try check(git_diff_index_to_workdir(&diff, repo, nil, &opts), "diff")
        case .staged:
            var tree: OpaquePointer?
            var head: OpaquePointer?
            if git_revparse_single(&head, repo, "HEAD^{tree}") == 0 { tree = head }
            defer { git_object_free(head) }
            try check(git_diff_tree_to_index(&diff, repo, tree, nil, &opts), "diff")
        case .commit(let id):
            let c = try peelCommit(repo, id)
            defer { git_commit_free(c) }
            var tree: OpaquePointer?, parentTree: OpaquePointer?
            try check(git_commit_tree(&tree, c), "diff")
            defer { git_tree_free(tree); git_tree_free(parentTree) }
            if git_commit_parentcount(c) > 0 {
                var p: OpaquePointer?
                try check(git_commit_parent(&p, c, 0), "diff")
                defer { git_commit_free(p) }
                try check(git_commit_tree(&parentTree, p), "diff")
            }
            try check(git_diff_tree_to_tree(&diff, repo, parentTree, tree, &opts), "diff")
            git_diff_find_similar(diff, nil)
        }
        defer { git_diff_free(diff) }

        var files: [FileDiff] = []
        for i in 0..<git_diff_num_deltas(diff) {
            guard let delta = git_diff_get_delta(diff, i)?.pointee else { continue }
            let oldPath = delta.status == GIT_DELTA_ADDED ? nil : str(delta.old_file.path)
            let newPath = delta.status == GIT_DELTA_DELETED ? nil : str(delta.new_file.path)
            if let file, file != newPath, file != oldPath { continue }

            var patch: OpaquePointer?
            try check(git_patch_from_diff(&patch, diff, i), "diff")
            defer { git_patch_free(patch) }
            // The binary flag is only reliable once the patch has loaded the file contents.
            let flags = git_patch_get_delta(patch)?.pointee.flags ?? delta.flags
            var fd = FileDiff(oldPath: oldPath, newPath: newPath, hunks: [],
                              isBinary: flags & GIT_DIFF_FLAG_BINARY.rawValue != 0)
            for h in 0..<git_patch_num_hunks(patch) {
                var hunkPtr: UnsafePointer<git_diff_hunk>?
                var lineCount = 0
                try check(git_patch_get_hunk(&hunkPtr, &lineCount, patch, h), "diff")
                let header = withUnsafeBytes(of: hunkPtr!.pointee.header) { raw -> String in
                    let n = Swift.min(hunkPtr!.pointee.header_len, raw.count)
                    return String(decoding: raw.prefix(n), as: UTF8.self)
                }.trimmingCharacters(in: .newlines)

                var lines: [DiffLine] = []
                for l in 0..<lineCount {
                    var linePtr: UnsafePointer<git_diff_line>?
                    try check(git_patch_get_line_in_hunk(&linePtr, patch, h, l), "diff")
                    let line = linePtr!.pointee
                    guard let origin = DiffLine.Origin(rawValue: String(UnicodeScalar(UInt8(bitPattern: line.origin)))) else { continue }
                    var text = line.content.map {
                        String(decoding: UnsafeRawBufferPointer(start: $0, count: line.content_len), as: UTF8.self)
                    } ?? ""
                    if text.hasSuffix("\n") { text.removeLast() }
                    lines.append(DiffLine(origin: origin, content: text,
                                          oldLineno: line.old_lineno > 0 ? Int(line.old_lineno) : nil,
                                          newLineno: line.new_lineno > 0 ? Int(line.new_lineno) : nil))
                }
                fd.hunks.append(DiffHunk(header: header, lines: lines))
            }
            files.append(fd)
        }
        return files
    }

    // MARK: Tags / remotes / stash

    static func tags(_ repo: Repo) throws -> [TagInfo] {
        var names = git_strarray()
        try check(git_tag_list(&names, repo), "tag")
        defer { git_strarray_dispose(&names) }
        return try (0..<names.count).map { i in
            let name = str(names.strings[i])
            var obj: OpaquePointer?
            try check(git_revparse_single(&obj, repo, "refs/tags/" + name), "tag")
            defer { git_object_free(obj) }
            if git_object_type(obj) == GIT_OBJECT_TAG {
                let msg = str(git_tag_message(obj)).split(separator: "\n").first.map(String.init)
                return TagInfo(name: name, targetId: oidString(git_tag_target_id(obj)),
                               message: (msg?.isEmpty ?? true) ? nil : msg)
            }
            return TagInfo(name: name, targetId: oidString(git_object_id(obj)))
        }
    }

    static func remotes(_ repo: Repo) throws -> [RemoteInfo] {
        var names = git_strarray()
        try check(git_remote_list(&names, repo), "remote")
        defer { git_strarray_dispose(&names) }
        return try (0..<names.count).map { i in
            let name = str(names.strings[i])
            var r: OpaquePointer?
            try check(git_remote_lookup(&r, repo, name), "remote")
            defer { git_remote_free(r) }
            let url = str(git_remote_url(r))
            let push = git_remote_pushurl(r).map { String(cString: $0) }
            return RemoteInfo(name: name, url: url, pushUrl: push == url ? nil : push)
        }
    }

    private final class StashBox { var entries: [StashEntry] = [] }

    static func stashes(_ repo: Repo) throws -> [StashEntry] {
        let box = StashBox()
        let rc = git_stash_foreach(repo, { index, message, _, payload in
            let box = Unmanaged<StashBox>.fromOpaque(payload!).takeUnretainedValue()
            box.entries.append(StashEntry(index: index, message: message.map { String(cString: $0) } ?? ""))
            return 0
        }, Unmanaged.passUnretained(box).toOpaque())
        try check(rc, "stash")
        return box.entries
    }

    // MARK: Writes — index

    private static func withIndex<T>(_ repo: Repo, _ body: (OpaquePointer) throws -> T) throws -> T {
        var index: OpaquePointer?
        try check(git_repository_index(&index, repo), "index")
        defer { git_index_free(index) }
        let result = try body(index!)
        try check(git_index_write(index), "index write")
        return result
    }

    private static func withPathspec<T>(_ paths: [String], _ body: (inout git_strarray) throws -> T) rethrows -> T {
        var cStrings = paths.map { strdup($0) }
        defer { cStrings.forEach { free($0) } }
        return try cStrings.withUnsafeMutableBufferPointer { buf in
            var arr = git_strarray(strings: buf.baseAddress, count: buf.count)
            return try body(&arr)
        }
    }

    static func stage(_ repo: Repo, file: String) throws {
        let workdir = git_repository_workdir(repo).map { String(cString: $0) } ?? ""
        let exists = FileManager.default.fileExists(atPath: workdir + file)
        try withIndex(repo) { index in
            try check(exists ? git_index_add_bypath(index, file) : git_index_remove_bypath(index, file), "add")
        }
    }

    static func stageAll(_ repo: Repo) throws {
        try withIndex(repo) { index in
            var all = git_strarray()
            try check(git_index_add_all(index, &all, UInt32(GIT_INDEX_ADD_DEFAULT.rawValue), nil, nil), "add")
            try check(git_index_update_all(index, &all, nil, nil), "add")
        }
    }

    static func unstage(_ repo: Repo, file: String) throws {
        var head: OpaquePointer?
        if git_revparse_single(&head, repo, "HEAD") != 0 { head = nil }   // unborn: drops the entry from the index
        defer { git_object_free(head) }
        try withPathspec([file]) { paths in try check(git_reset_default(repo, head, &paths), "reset") }
    }

    static func discard(_ repo: Repo, file: String) throws {
        var opts = git_checkout_options()
        try check(git_checkout_options_init(&opts, UInt32(GIT_CHECKOUT_OPTIONS_VERSION)), "checkout")
        opts.checkout_strategy = GIT_CHECKOUT_FORCE.rawValue
        try withPathspec([file]) { paths in
            opts.paths = paths
            try check(git_checkout_index(repo, nil, &opts), "checkout")
        }
    }

    // MARK: Writes — commit

    static func commit(_ repo: Repo, message: String, amend: Bool) throws -> String {
        var sig: UnsafeMutablePointer<git_signature>?
        let rc = git_signature_default(&sig, repo)
        guard rc == 0 else {
            throw GitError(args: ["commit"], exitCode: rc,
                           stderr: "Set user.name and user.email (git config --global user.name \"…\") before committing.")
        }
        defer { git_signature_free(sig) }

        var treeOid = git_oid()
        try withIndex(repo) { index in try check(git_index_write_tree(&treeOid, index), "commit") }
        var tree: OpaquePointer?
        try check(git_tree_lookup(&tree, repo, &treeOid), "commit")
        defer { git_tree_free(tree) }

        let text = message.trimmingCharacters(in: .whitespacesAndNewlines) + "\n"
        var oid = git_oid()
        if git_repository_head_unborn(repo) == 1 {
            try check(git_commit_create(&oid, repo, "HEAD", sig, sig, nil, text, tree, 0, nil), "commit")
        } else {
            let parent = try peelCommit(repo, "HEAD")
            defer { git_commit_free(parent) }
            if amend {
                try check(git_commit_amend(&oid, parent, "HEAD", nil, sig, nil, text, tree), "commit")
            } else {
                // Finishing a merge: MERGE_HEAD entries become extra parents.
                var parents: [OpaquePointer?] = [parent]
                var extra: [OpaquePointer?] = []
                if git_repository_state(repo) == 1 {
                    final class Box { var ids: [git_oid] = [] }
                    let box = Box()
                    _ = git_repository_mergehead_foreach(repo, { oid, payload in
                        Unmanaged<Box>.fromOpaque(payload!).takeUnretainedValue().ids.append(oid!.pointee)
                        return 0
                    }, Unmanaged.passUnretained(box).toOpaque())
                    for var id in box.ids {
                        var c: OpaquePointer?
                        if git_commit_lookup(&c, repo, &id) == 0 { extra.append(c) }
                    }
                }
                defer { extra.forEach { git_commit_free($0) } }
                parents += extra
                try check(git_commit_create(&oid, repo, "HEAD", sig, sig, nil, text, tree, parents.count, &parents), "commit")
            }
        }
        if git_repository_state(repo) != 0 { git_repository_state_cleanup(repo) }
        return oidString(&oid)
    }

    // MARK: Writes — branches / checkout

    static func checkout(_ repo: Repo, branch name: String) throws {
        var ref: OpaquePointer?
        try check(git_branch_lookup(&ref, repo, name, GIT_BRANCH_LOCAL), "switch")
        defer { git_reference_free(ref) }
        let refName = String(cString: git_reference_name(ref))
        let commit = try peelCommit(repo, refName)
        defer { git_commit_free(commit) }

        var opts = git_checkout_options()
        try check(git_checkout_options_init(&opts, UInt32(GIT_CHECKOUT_OPTIONS_VERSION)), "switch")
        opts.checkout_strategy = GIT_CHECKOUT_SAFE.rawValue   // refuses to clobber local changes
        try check(git_checkout_tree(repo, commit, &opts), "switch")
        try check(git_repository_set_head(repo, refName), "switch")
    }

    static func createBranch(_ repo: Repo, _ name: String, from ref: String?) throws {
        let commit = try peelCommit(repo, ref ?? "HEAD")
        defer { git_commit_free(commit) }
        var out: OpaquePointer?
        try check(git_branch_create(&out, repo, name, commit, 0), "branch")
        git_reference_free(out)
    }

    static func deleteBranch(_ repo: Repo, _ name: String, force: Bool) throws {
        var ref: OpaquePointer?
        try check(git_branch_lookup(&ref, repo, name, GIT_BRANCH_LOCAL), "branch")
        defer { git_reference_free(ref) }
        if !force, let tip = git_reference_target(ref) {
            let head = try peelCommit(repo, "HEAD")
            defer { git_commit_free(head) }
            let headOid = git_commit_id(head)!
            let merged = git_oid_equal(headOid, tip) == 1 || git_graph_descendant_of(repo, headOid, tip) == 1
            if !merged {
                throw GitError(args: ["branch"], exitCode: 1,
                               stderr: "The branch '\(name)' is not fully merged.")
            }
        }
        try check(git_branch_delete(ref), "branch")
    }

    static func renameBranch(_ repo: Repo, _ old: String, to new: String) throws {
        var ref: OpaquePointer?
        try check(git_branch_lookup(&ref, repo, old, GIT_BRANCH_LOCAL), "branch")
        defer { git_reference_free(ref) }
        var out: OpaquePointer?
        try check(git_branch_move(&out, ref, new, 0), "branch")
        git_reference_free(out)
    }

    // MARK: Writes — tags / remotes

    static func createTag(_ repo: Repo, _ name: String, at ref: String, message: String?) throws {
        var obj: OpaquePointer?
        try check(git_revparse_single(&obj, repo, ref), "tag")
        defer { git_object_free(obj) }
        var oid = git_oid()
        if let message {
            var sig: UnsafeMutablePointer<git_signature>?
            try check(git_signature_default(&sig, repo), "tag")
            defer { git_signature_free(sig) }
            try check(git_tag_create(&oid, repo, name, obj, sig, message, 0), "tag")
        } else {
            try check(git_tag_create_lightweight(&oid, repo, name, obj, 0), "tag")
        }
    }

    static func deleteTag(_ repo: Repo, _ name: String) throws {
        try check(git_tag_delete(repo, name), "tag")
    }

    static func addRemote(_ repo: Repo, _ name: String, url: String) throws {
        var r: OpaquePointer?
        try check(git_remote_create(&r, repo, name, url), "remote")
        git_remote_free(r)
    }

    static func removeRemote(_ repo: Repo, _ name: String) throws {
        try check(git_remote_delete(repo, name), "remote")
    }

    static func initRepo(path: String, bare: Bool) throws {
        _ = initialised
        var repo: Repo?
        try check(git_repository_init(&repo, path, bare ? 1 : 0), "init")
        git_repository_free(repo)
    }

    // MARK: Auth

    final class AuthContext {
        let provider: CredentialProvider
        var userpassTries = 0
        var missingHost: String?
        init(_ provider: @escaping CredentialProvider) { self.provider = provider }
    }

    private static let credentialCallback: git_credential_acquire_cb = { out, url, userFromUrl, allowed, payload in
        let ctx = Unmanaged<AuthContext>.fromOpaque(payload!).takeUnretainedValue()
        if allowed & GIT_CREDENTIAL_USERPASS_PLAINTEXT.rawValue != 0 {
            let host = url.flatMap { URL(string: String(cString: $0))?.host } ?? ""
            guard let cred = ctx.provider(host) else {
                ctx.missingHost = host
                return Int32(GIT_PASSTHROUGH.rawValue)
            }
            ctx.userpassTries += 1
            if ctx.userpassTries > 1 { return Int32(GIT_EAUTH.rawValue) }   // token was rejected; stop retrying
            return git_credential_userpass_plaintext_new(out, cred.username, cred.token)
        }
        if allowed & GIT_CREDENTIAL_SSH_KEY.rawValue != 0 {
            ctx.userpassTries += 1
            if ctx.userpassTries > 1 { return Int32(GIT_EAUTH.rawValue) }
            return git_credential_ssh_key_from_agent(out, userFromUrl.map { String(cString: $0) } ?? "git")
        }
        return Int32(GIT_PASSTHROUGH.rawValue)
    }

    private static func withCallbacks<T>(_ provider: @escaping CredentialProvider,
                                         _ body: (inout git_remote_callbacks) throws -> T) throws -> T {
        let ctx = AuthContext(provider)
        var cb = git_remote_callbacks()
        try check(git_remote_init_callbacks(&cb, UInt32(GIT_REMOTE_CALLBACKS_VERSION)), "callbacks")
        cb.credentials = credentialCallback
        cb.payload = Unmanaged.passUnretained(ctx).toOpaque()
        do { return try withExtendedLifetime(ctx) { try body(&cb) } }
        catch let e as GitError {
            if let host = ctx.missingHost, !host.isEmpty {
                throw GitError(args: e.args, exitCode: e.exitCode,
                               stderr: "No access token saved for \(host). Add one in Settings → Accounts.\n\(e.stderr)")
            }
            throw e
        }
    }

    // MARK: Sync

    static func fetch(_ repo: Repo, remote name: String?, credentials: @escaping CredentialProvider) throws {
        var names = git_strarray()
        if let name { _ = name } else { try check(git_remote_list(&names, repo), "fetch") }
        defer { if name == nil { git_strarray_dispose(&names) } }
        let all = name.map { [$0] } ?? (0..<names.count).map { str(names.strings[$0]) }

        for remoteName in all {
            var remote: OpaquePointer?
            try check(git_remote_lookup(&remote, repo, remoteName), "fetch")
            defer { git_remote_free(remote) }
            try withCallbacks(credentials) { cb in
                var opts = git_fetch_options()
                try check(git_fetch_options_init(&opts, UInt32(GIT_FETCH_OPTIONS_VERSION)), "fetch")
                opts.callbacks = cb
                opts.prune = GIT_FETCH_PRUNE
                try check(git_remote_fetch(remote, nil, &opts, nil), "fetch")
            }
        }
    }

    /// Force push that refuses to overwrite commits you haven't seen (like `--force-with-lease`):
    /// the remote-tracking ref must not move when we refresh it right before pushing.
    static func pushForceWithLease(_ repo: Repo, remote: String, branch: String,
                                   credentials: @escaping CredentialProvider) throws {
        func trackingId() -> String? {
            var oid = git_oid()
            guard git_reference_name_to_id(&oid, repo, "refs/remotes/\(remote)/\(branch)") == 0 else { return nil }
            return withUnsafePointer(to: &oid) { oidString($0) }
        }
        let before = trackingId()
        try fetch(repo, remote: remote, credentials: credentials)
        let after = trackingId()
        if before != after {
            throw GitError(args: ["push"], exitCode: 1, stderr:
                "Stale info: \(remote)/\(branch) has new commits you haven't fetched. They were fetched now — review them, then push again.")
        }
        try push(repo, remote: remote, branch: branch, force: true, credentials: credentials)
    }

    static func push(_ repo: Repo, remote name: String, branch: String, force: Bool,
                     credentials: @escaping CredentialProvider) throws {
        var remote: OpaquePointer?
        try check(git_remote_lookup(&remote, repo, name), "push")
        defer { git_remote_free(remote) }
        let spec = "\(force ? "+" : "")refs/heads/\(branch):refs/heads/\(branch)"
        try withCallbacks(credentials) { cb in
            var opts = git_push_options()
            try check(git_push_options_init(&opts, UInt32(GIT_PUSH_OPTIONS_VERSION)), "push")
            opts.callbacks = cb
            try withPathspec([spec]) { refspecs in
                try check(git_remote_push(remote, &refspecs, &opts), "push")
            }
        }
        // `-u` behaviour: track the remote branch if nothing is tracked yet.
        var local: OpaquePointer?
        if git_branch_lookup(&local, repo, branch, GIT_BRANCH_LOCAL) == 0 {
            var up: OpaquePointer?
            if git_branch_upstream(&up, local) != 0 { _ = git_branch_set_upstream(local, "\(name)/\(branch)") }
            git_reference_free(up)
            git_reference_free(local)
        }
    }

    static func clone(url: String, to path: String, credentials: @escaping CredentialProvider) throws {
        _ = initialised
        try withCallbacks(credentials) { cb in
            var opts = git_clone_options()
            try check(git_clone_options_init(&opts, UInt32(GIT_CLONE_OPTIONS_VERSION)), "clone")
            opts.fetch_opts.callbacks = cb
            var repo: Repo?
            try check(git_clone(&repo, url, path, &opts), "clone")
            git_repository_free(repo)
        }
    }

    // MARK: Merge / cherry-pick / revert / reset

    private static func annotated(_ repo: Repo, _ name: String) throws -> OpaquePointer {
        var ref: OpaquePointer?
        var out: OpaquePointer?
        if git_reference_dwim(&ref, repo, name) == 0 {
            defer { git_reference_free(ref) }
            try check(git_annotated_commit_from_ref(&out, repo, ref), "merge")
        } else {
            var obj: OpaquePointer?
            try check(git_revparse_single(&obj, repo, name), "merge \(name)")
            defer { git_object_free(obj) }
            try check(git_annotated_commit_lookup(&out, repo, git_object_id(obj)), "merge")
        }
        return out!
    }

    private static func conflictError(_ what: String) -> GitError {
        GitError(args: [what], exitCode: 1,
                 stderr: "\(what.capitalized) stopped with conflicts. Resolve them, stage the files and commit, or abort.")
    }

    static func merge(_ repo: Repo, _ name: String) throws {
        let theirs = try annotated(repo, name)
        defer { git_annotated_commit_free(theirs) }
        var heads: [OpaquePointer?] = [theirs]
        var analysis = GIT_MERGE_ANALYSIS_NONE
        var pref = GIT_MERGE_PREFERENCE_NONE
        try check(git_merge_analysis(&analysis, &pref, repo, &heads, 1), "merge")
        let a = analysis.rawValue

        if a & GIT_MERGE_ANALYSIS_UP_TO_DATE.rawValue != 0 { return }

        if a & GIT_MERGE_ANALYSIS_UNBORN.rawValue != 0 || (a & GIT_MERGE_ANALYSIS_FASTFORWARD.rawValue != 0
            && pref.rawValue & GIT_MERGE_PREFERENCE_NO_FASTFORWARD.rawValue == 0) {
            let target = git_annotated_commit_id(theirs)!
            var commit: OpaquePointer?
            try check(git_commit_lookup(&commit, repo, target), "merge")
            defer { git_commit_free(commit) }
            var co = git_checkout_options()
            try check(git_checkout_options_init(&co, UInt32(GIT_CHECKOUT_OPTIONS_VERSION)), "merge")
            co.checkout_strategy = GIT_CHECKOUT_SAFE.rawValue
            try check(git_checkout_tree(repo, commit, &co), "merge")
            var head: OpaquePointer?
            if git_repository_head(&head, repo) == 0 {
                defer { git_reference_free(head) }
                var moved: OpaquePointer?
                try check(git_reference_set_target(&moved, head, target, "merge: fast-forward"), "merge")
                git_reference_free(moved)
            } else {
                var unborn: OpaquePointer?
                try check(git_reference_lookup(&unborn, repo, "HEAD"), "merge")
                defer { git_reference_free(unborn) }
                var created: OpaquePointer?
                try check(git_reference_create(&created, repo, git_reference_symbolic_target(unborn), target, 1, nil), "merge")
                git_reference_free(created)
            }
            return
        }

        guard a & GIT_MERGE_ANALYSIS_NORMAL.rawValue != 0 else {
            throw GitError(args: ["merge"], exitCode: 1, stderr: "Cannot merge: nothing to merge.")
        }

        var mo = git_merge_options()
        try check(git_merge_options_init(&mo, UInt32(GIT_MERGE_OPTIONS_VERSION)), "merge")
        var co = git_checkout_options()
        try check(git_checkout_options_init(&co, UInt32(GIT_CHECKOUT_OPTIONS_VERSION)), "merge")
        co.checkout_strategy = GIT_CHECKOUT_SAFE.rawValue | GIT_CHECKOUT_ALLOW_CONFLICTS.rawValue
        try check(git_merge(repo, &heads, 1, &mo, &co), "merge")

        try withIndexNoWrite(repo) { index in
            if git_index_has_conflicts(index) == 1 { throw conflictError("merge") }
        }
        let headCommit = try peelCommit(repo, "HEAD")
        defer { git_commit_free(headCommit) }
        var theirCommit: OpaquePointer?
        try check(git_commit_lookup(&theirCommit, repo, git_annotated_commit_id(theirs)), "merge")
        defer { git_commit_free(theirCommit) }
        try commitIndex(repo, message: "Merge \(name)", parents: [headCommit, theirCommit!], author: nil)
        try check(git_repository_state_cleanup(repo), "merge")
    }

    private static func withIndexNoWrite<T>(_ repo: Repo, _ body: (OpaquePointer) throws -> T) throws -> T {
        var index: OpaquePointer?
        try check(git_repository_index(&index, repo), "index")
        defer { git_index_free(index) }
        return try body(index!)
    }

    /// Commits the current index on top of `parents`, optionally keeping another commit's author.
    private static func commitIndex(_ repo: Repo, message: String, parents: [OpaquePointer],
                                    author: UnsafePointer<git_signature>?) throws {
        var committer: UnsafeMutablePointer<git_signature>?
        let rc = git_signature_default(&committer, repo)
        guard rc == 0 else {
            throw GitError(args: ["commit"], exitCode: rc,
                           stderr: "Set user.name and user.email (git config --global user.name \"…\") before committing.")
        }
        defer { git_signature_free(committer) }
        var treeOid = git_oid()
        try withIndex(repo) { index in try check(git_index_write_tree(&treeOid, index), "commit") }
        var tree: OpaquePointer?
        try check(git_tree_lookup(&tree, repo, &treeOid), "commit")
        defer { git_tree_free(tree) }
        var oid = git_oid()
        var ps: [OpaquePointer?] = parents
        try check(git_commit_create(&oid, repo, "HEAD", author ?? UnsafePointer(committer), committer, nil,
                                    message, tree, ps.count, &ps), "commit")
    }

    static func abortMerge(_ repo: Repo) throws {
        let head = try peelCommit(repo, "HEAD")
        defer { git_commit_free(head) }
        var co = git_checkout_options()
        try check(git_checkout_options_init(&co, UInt32(GIT_CHECKOUT_OPTIONS_VERSION)), "merge")
        co.checkout_strategy = GIT_CHECKOUT_FORCE.rawValue
        try check(git_reset(repo, head, GIT_RESET_HARD, &co), "merge --abort")
        try check(git_repository_state_cleanup(repo), "merge --abort")
    }

    static func reset(_ repo: Repo, to ref: String, mode: String) throws {
        var obj: OpaquePointer?
        try check(git_revparse_single(&obj, repo, ref), "reset")
        defer { git_object_free(obj) }
        let kind: git_reset_t = mode == "hard" ? GIT_RESET_HARD : mode == "soft" ? GIT_RESET_SOFT : GIT_RESET_MIXED
        try check(git_reset(repo, obj, kind, nil), "reset")
    }

    static func cherryPick(_ repo: Repo, _ id: String) throws {
        let pick = try peelCommit(repo, id)
        defer { git_commit_free(pick) }
        try check(git_cherrypick(repo, pick, nil), "cherry-pick")
        let hasConflicts = try withIndexNoWrite(repo) { git_index_has_conflicts($0) == 1 }
        if hasConflicts { throw conflictError("cherry-pick") }
        let head = try peelCommit(repo, "HEAD")
        defer { git_commit_free(head) }
        try commitIndex(repo, message: str(git_commit_message(pick)), parents: [head], author: git_commit_author(pick))
        try check(git_repository_state_cleanup(repo), "cherry-pick")
    }

    static func revert(_ repo: Repo, _ id: String) throws {
        let target = try peelCommit(repo, id)
        defer { git_commit_free(target) }
        try check(git_revert(repo, target, nil), "revert")
        let hasConflicts = try withIndexNoWrite(repo) { git_index_has_conflicts($0) == 1 }
        if hasConflicts { throw conflictError("revert") }
        let head = try peelCommit(repo, "HEAD")
        defer { git_commit_free(head) }
        let msg = "Revert \"\(str(git_commit_summary(target)))\"\n\nThis reverts commit \(oidString(git_commit_id(target))).\n"
        try commitIndex(repo, message: msg, parents: [head], author: nil)
        try check(git_repository_state_cleanup(repo), "revert")
    }

    // MARK: Stash

    static func stashSave(_ repo: Repo, message: String?) throws {
        var sig: UnsafeMutablePointer<git_signature>?
        try check(git_signature_default(&sig, repo), "stash")
        defer { git_signature_free(sig) }
        var oid = git_oid()
        let rc = git_stash_save(&oid, repo, sig, message, UInt32(GIT_STASH_INCLUDE_UNTRACKED.rawValue))
        if rc == Int32(GIT_ENOTFOUND.rawValue) {
            throw GitError(args: ["stash"], exitCode: rc, stderr: "No local changes to save.")
        }
        try check(rc, "stash")
    }

    static func stashPop(_ repo: Repo, _ index: Int) throws {
        var opts = git_stash_apply_options()
        try check(git_stash_apply_options_init(&opts, UInt32(GIT_STASH_APPLY_OPTIONS_VERSION)), "stash")
        try check(git_stash_pop(repo, index, &opts), "stash pop")
    }

    static func stashDrop(_ repo: Repo, _ index: Int) throws {
        try check(git_stash_drop(repo, index), "stash drop")
    }

    // MARK: Config

    private static func openConfig(_ repo: Repo?, _ scope: ConfigScope) throws -> OpaquePointer {
        var cfg: OpaquePointer?
        switch scope {
        case .local:
            guard let repo else { throw GitError(args: ["config"], exitCode: 1, stderr: "No repository") }
            var full: OpaquePointer?
            try check(git_repository_config(&full, repo), "config")
            defer { git_config_free(full) }
            try check(git_config_open_level(&cfg, full, GIT_CONFIG_LEVEL_LOCAL), "config")
        case .global:
            var def: OpaquePointer?
            try check(git_config_open_default(&def), "config")
            defer { git_config_free(def) }
            let rc = git_config_open_level(&cfg, def, GIT_CONFIG_LEVEL_GLOBAL)
            if rc == Int32(GIT_ENOTFOUND.rawValue) {   // no ~/.gitconfig yet
                let home = FileManager.default.homeDirectoryForCurrentUser.path + "/.gitconfig"
                try check(git_config_add_file_ondisk(def, home, GIT_CONFIG_LEVEL_GLOBAL, nil, 1), "config")
                try check(git_config_open_level(&cfg, def, GIT_CONFIG_LEVEL_GLOBAL), "config")
            } else { try check(rc, "config") }
        }
        return cfg!
    }

    static func configList(_ repo: Repo?, _ scope: ConfigScope) throws -> [ConfigEntry] {
        let cfg = try openConfig(repo, scope)
        defer { git_config_free(cfg) }
        var it: UnsafeMutablePointer<git_config_iterator>?
        try check(git_config_iterator_new(&it, cfg), "config")
        defer { git_config_iterator_free(it) }
        var out: [ConfigEntry] = []
        var entry: UnsafeMutablePointer<git_config_entry>?
        while git_config_next(&entry, it) == 0 {
            if let e = entry?.pointee { out.append(ConfigEntry(key: str(e.name), value: str(e.value))) }
        }
        return out
    }

    static func configSet(_ repo: Repo?, _ scope: ConfigScope, key: String, value: String) throws {
        let cfg = try openConfig(repo, scope)
        defer { git_config_free(cfg) }
        try check(git_config_set_string(cfg, key, value), "config")
    }

    static func configUnset(_ repo: Repo?, _ scope: ConfigScope, key: String) throws {
        let cfg = try openConfig(repo, scope)
        defer { git_config_free(cfg) }
        let rc = git_config_delete_entry(cfg, key)
        if rc != Int32(GIT_ENOTFOUND.rawValue) { try check(rc, "config") }
    }

    // MARK: Conflicts

    private static func blobText(_ repo: Repo, _ entry: UnsafePointer<git_index_entry>?) -> String? {
        guard let entry else { return nil }
        var blob: OpaquePointer?
        var id = entry.pointee.id
        guard git_blob_lookup(&blob, repo, &id) == 0 else { return nil }
        defer { git_blob_free(blob) }
        let size = Int(git_blob_rawsize(blob))
        guard let raw = git_blob_rawcontent(blob) else { return "" }
        return String(decoding: UnsafeRawBufferPointer(start: raw, count: size), as: UTF8.self)
    }

    static func conflicts(_ repo: Repo) throws -> [ConflictFile] {
        try withIndexNoWrite(repo) { index in
            var it: OpaquePointer?
            try check(git_index_conflict_iterator_new(&it, index), "conflicts")
            defer { git_index_conflict_iterator_free(it) }
            var out: [ConflictFile] = []
            var a: UnsafePointer<git_index_entry>?, o: UnsafePointer<git_index_entry>?, t: UnsafePointer<git_index_entry>?
            while git_index_conflict_next(&a, &o, &t, it) == 0 {
                let path = str((o ?? t ?? a)?.pointee.path)
                out.append(ConflictFile(path: path, ancestor: blobText(repo, a),
                                        ours: blobText(repo, o), theirs: blobText(repo, t)))
            }
            return out
        }
    }

    /// Writes the chosen content into the work tree and stages it, which clears the conflict entries.
    static func resolve(_ repo: Repo, file: String, choice: ConflictChoice) throws {
        let all = try conflicts(repo)
        guard let c = all.first(where: { $0.path == file }) else { return }
        let text: String?
        switch choice {
        case .ours: text = c.ours
        case .theirs: text = c.theirs
        case .both: text = (c.ours ?? "") + (c.theirs ?? "")
        case .custom(let t): text = t
        }
        let workdir = git_repository_workdir(repo).map { String(cString: $0) } ?? ""
        let full = workdir + file
        if let text {
            try text.write(toFile: full, atomically: true, encoding: .utf8)
            try stage(repo, file: file)
        } else {
            try? FileManager.default.removeItem(atPath: full)   // deleted on the chosen side
            try withIndex(repo) { index in try check(git_index_remove_bypath(index, file), "resolve") }
        }
    }

    // MARK: Tree / blob / blame

    static func tree(_ repo: Repo, ref: String) throws -> [TreeEntry] {
        let commit = try peelCommit(repo, ref)
        defer { git_commit_free(commit) }
        var tree: OpaquePointer?
        try check(git_commit_tree(&tree, commit), "tree")
        defer { git_tree_free(tree) }

        final class Box { var entries: [TreeEntry] = [] }
        let box = Box()
        try check(git_tree_walk(tree, GIT_TREEWALK_PRE, { root, entry, payload in
            let box = Unmanaged<Box>.fromOpaque(payload!).takeUnretainedValue()
            let name = String(cString: git_tree_entry_name(entry))
            let dir = root.map { String(cString: $0) } ?? ""
            let kind = git_tree_entry_type(entry)
            if kind == GIT_OBJECT_TREE || kind == GIT_OBJECT_BLOB {
                box.entries.append(TreeEntry(path: dir + name, isDirectory: kind == GIT_OBJECT_TREE))
            }
            return 0
        }, Unmanaged.passUnretained(box).toOpaque()), "tree")
        return box.entries
    }

    static func blob(_ repo: Repo, ref: String, path: String) throws -> BlobContent {
        let commit = try peelCommit(repo, ref)
        defer { git_commit_free(commit) }
        var tree: OpaquePointer?
        try check(git_commit_tree(&tree, commit), "blob")
        defer { git_tree_free(tree) }
        var entry: OpaquePointer?
        try check(git_tree_entry_bypath(&entry, tree, path), "blob")
        defer { git_tree_entry_free(entry) }
        var blob: OpaquePointer?
        try check(git_blob_lookup(&blob, repo, git_tree_entry_id(entry)), "blob")
        defer { git_blob_free(blob) }
        let size = Int(git_blob_rawsize(blob))
        if git_blob_is_binary(blob) == 1 { return .binary(size: size) }
        guard let raw = git_blob_rawcontent(blob) else { return .text("") }
        return .text(String(decoding: UnsafeRawBufferPointer(start: raw, count: size), as: UTF8.self))
    }

    static func blame(_ repo: Repo, path: String) throws -> [BlameLine] {
        guard case .text(let text) = try blob(repo, ref: "HEAD", path: path) else { return [] }
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
            .dropLast(text.hasSuffix("\n") ? 1 : 0).map(String.init)

        var b: OpaquePointer?
        try check(git_blame_file(&b, repo, path, nil), "blame")
        defer { git_blame_free(b) }

        var summaries: [String: String] = [:]
        var out: [BlameLine] = []
        for i in 0..<git_blame_get_hunk_count(b) {
            guard let h = git_blame_get_hunk_byindex(b, i)?.pointee else { continue }
            var oid = h.final_commit_id
            let id = oidString(&oid)
            if summaries[id] == nil {
                var c: OpaquePointer?
                if git_commit_lookup(&c, repo, &oid) == 0 { summaries[id] = str(git_commit_summary(c)); git_commit_free(c) }
            }
            let sig = h.final_signature?.pointee
            for n in 0..<h.lines_in_hunk {
                let lineNo = h.final_start_line_number + n
                out.append(BlameLine(
                    lineNo: lineNo, commitId: id, author: str(sig?.name),
                    time: Date(timeIntervalSince1970: TimeInterval(sig?.when.time ?? 0)),
                    summary: summaries[id] ?? "",
                    content: lineNo >= 1 && lineNo <= lines.count ? lines[lineNo - 1] : ""))
            }
        }
        return out.sorted { $0.lineNo < $1.lineNo }
    }

    // MARK: Submodules

    static func submodules(_ repo: Repo) throws -> [SubmoduleInfo] {
        final class Box { var out: [SubmoduleInfo] = []; var repo: Repo? }
        let box = Box(); box.repo = repo
        try check(git_submodule_foreach(repo, { sm, name, payload in
            let box = Unmanaged<Box>.fromOpaque(payload!).takeUnretainedValue()
            let head = git_submodule_head_id(sm).map { Git2.oidString($0) }
            box.out.append(SubmoduleInfo(name: String(cString: name!), path: String(cString: git_submodule_path(sm)),
                                         url: git_submodule_url(sm).map { String(cString: $0) }, headId: head))
            return 0
        }, Unmanaged.passUnretained(box).toOpaque()), "submodule")
        return box.out
    }

    static func updateSubmodules(_ repo: Repo) throws {
        final class Box { var failure: Int32 = 0 }
        let box = Box()
        try check(git_submodule_foreach(repo, { sm, _, payload in
            let box = Unmanaged<Box>.fromOpaque(payload!).takeUnretainedValue()
            let rc = git_submodule_update(sm, 1, nil)
            if rc < 0 { box.failure = rc }
            return 0
        }, Unmanaged.passUnretained(box).toOpaque()), "submodule")
        if box.failure < 0 { throw lastError(box.failure, "submodule update") }
    }

    // MARK: Rewrite history (reword / fixup)

    /// Rebuilds `target..HEAD` on top of `newTarget`, replaying each commit in memory so a conflict leaves the repo untouched.
    /// Returns the new tip. Only linear history above `target` is supported.
    private static func replay(_ repo: Repo, target: OpaquePointer, newTarget newTargetOid: git_oid, committer: UnsafeMutablePointer<git_signature>) throws -> git_oid {
        // Commits above the target, newest first, along the first-parent chain.
        var chain: [OpaquePointer] = []
        defer { chain.forEach { git_commit_free($0) } }
        var cur = try peelCommit(repo, "HEAD")
        var targetId = git_commit_id(target)!.pointee
        var curId = git_commit_id(cur)!.pointee
        while git_oid_equal(&curId, &targetId) == 0 {
            let parentCount = git_commit_parentcount(cur)
            if parentCount != 1 {
                git_commit_free(cur)
                throw GitError(args: ["rewrite"], exitCode: 1, stderr: parentCount == 0
                    ? "That commit isn't on the current branch's history."
                    : "A merge commit sits above it; rewriting across merges isn't supported.")
            }
            chain.append(cur)
            var parent: OpaquePointer?
            try check(git_commit_parent(&parent, cur, 0), "rewrite")
            cur = parent!
            curId = git_commit_id(cur)!.pointee
        }
        git_commit_free(cur)

        var tipOid = newTargetOid
        for original in chain.reversed() {
            var tip: OpaquePointer?
            try check(git_commit_lookup(&tip, repo, &tipOid), "rewrite")
            defer { git_commit_free(tip) }
            var idx: OpaquePointer?
            let rc = git_cherrypick_commit(&idx, repo, original, tip, 0, nil)
            try check(rc, "rewrite")
            defer { git_index_free(idx) }
            if git_index_has_conflicts(idx) == 1 {
                throw GitError(args: ["rewrite"], exitCode: 1, stderr:
                    "Replaying \(shortOid(git_commit_id(original))) conflicts with the change; nothing was modified.")
            }
            var treeOid = git_oid()
            try check(git_index_write_tree_to(&treeOid, idx, repo), "rewrite")
            var tree: OpaquePointer?
            try check(git_tree_lookup(&tree, repo, &treeOid), "rewrite")
            defer { git_tree_free(tree) }
            var parents: [OpaquePointer?] = [tip]
            var out = git_oid()
            try check(git_commit_create(&out, repo, nil, git_commit_author(original), committer, nil,
                                        git_commit_message(original), tree, 1, &parents), "rewrite")
            tipOid = out
        }
        return tipOid
    }

    private static func shortOid(_ oid: UnsafePointer<git_oid>!) -> String { String(oidString(oid).prefix(7)) }

    private static func moveHead(_ repo: Repo, to oid: git_oid, message: String) throws {
        var head: OpaquePointer?
        try check(git_repository_head(&head, repo), "rewrite")
        defer { git_reference_free(head) }
        guard git_reference_is_branch(head) == 1 else {
            throw GitError(args: ["rewrite"], exitCode: 1, stderr: "Check out a branch first; HEAD is detached.")
        }
        var o = oid
        var moved: OpaquePointer?
        try check(git_reference_set_target(&moved, head, &o, message), "rewrite")
        git_reference_free(moved)
    }

    private static func requireClean(_ repo: Repo) throws {
        if git_repository_state(repo) != 0 {
            throw GitError(args: ["rewrite"], exitCode: 1, stderr: "Finish or abort the current merge/rebase first.")
        }
    }

    /// Changes the message of any commit on the current branch and replays the commits above it.
    static func reword(_ repo: Repo, commit spec: String, message: String) throws {
        try requireClean(repo)
        var sig: UnsafeMutablePointer<git_signature>?
        try check(git_signature_default(&sig, repo), "reword")
        defer { git_signature_free(sig) }
        let target = try peelCommit(repo, spec)
        defer { git_commit_free(target) }

        var tree: OpaquePointer?
        try check(git_commit_tree(&tree, target), "reword")
        defer { git_tree_free(tree) }
        var parents: [OpaquePointer?] = []
        defer { parents.forEach { git_commit_free($0) } }
        for i in 0..<git_commit_parentcount(target) {
            var p: OpaquePointer?
            try check(git_commit_parent(&p, target, i), "reword")
            parents.append(p)
        }
        let text = message.trimmingCharacters(in: .whitespacesAndNewlines) + "\n"
        var newTarget = git_oid()
        try check(git_commit_create(&newTarget, repo, nil, git_commit_author(target), sig, nil, text, tree,
                                    parents.count, &parents), "reword")
        let tip = try replay(repo, target: target, newTarget: newTarget, committer: sig!)
        try moveHead(repo, to: tip, message: "reword: \(shortOid(git_commit_id(target)))")
    }

    /// Folds the staged changes into an earlier commit (keeping its message) and replays the commits above it.
    static func fixup(_ repo: Repo, into spec: String) throws {
        try requireClean(repo)
        var sig: UnsafeMutablePointer<git_signature>?
        try check(git_signature_default(&sig, repo), "fixup")
        defer { git_signature_free(sig) }
        let target = try peelCommit(repo, spec)
        defer { git_commit_free(target) }
        guard git_commit_parentcount(target) <= 1 else {
            throw GitError(args: ["fixup"], exitCode: 1, stderr: "Can't fold changes into a merge commit.")
        }
        let head = try peelCommit(repo, "HEAD")
        defer { git_commit_free(head) }

        var headTree: OpaquePointer?, targetTree: OpaquePointer?, indexTree: OpaquePointer?
        try check(git_commit_tree(&headTree, head), "fixup"); defer { git_tree_free(headTree) }
        try check(git_commit_tree(&targetTree, target), "fixup"); defer { git_tree_free(targetTree) }
        var indexOid = git_oid()
        try withIndex(repo) { index in try check(git_index_write_tree(&indexOid, index), "fixup") }
        try check(git_tree_lookup(&indexTree, repo, &indexOid), "fixup"); defer { git_tree_free(indexTree) }
        if git_oid_equal(git_tree_id(indexTree), git_tree_id(headTree)) == 1 {
            throw GitError(args: ["fixup"], exitCode: 1, stderr: "Nothing is staged.")
        }

        // staged change = HEAD→index, applied on top of the target's tree
        var merged: OpaquePointer?
        try check(git_merge_trees(&merged, repo, headTree, targetTree, indexTree, nil), "fixup")
        defer { git_index_free(merged) }
        if git_index_has_conflicts(merged) == 1 {
            throw GitError(args: ["fixup"], exitCode: 1, stderr:
                "The staged changes conflict with \(shortOid(git_commit_id(target))); nothing was modified.")
        }
        var newTreeOid = git_oid()
        try check(git_index_write_tree_to(&newTreeOid, merged, repo), "fixup")
        var newTree: OpaquePointer?
        try check(git_tree_lookup(&newTree, repo, &newTreeOid), "fixup"); defer { git_tree_free(newTree) }
        var parents: [OpaquePointer?] = []      // empty when the target is the root commit
        defer { parents.forEach { git_commit_free($0) } }
        if git_commit_parentcount(target) == 1 {
            var parent: OpaquePointer?
            try check(git_commit_parent(&parent, target, 0), "fixup")
            parents.append(parent)
        }
        var newTarget = git_oid()
        try check(git_commit_create(&newTarget, repo, nil, git_commit_author(target), sig, nil,
                                    git_commit_message(target), newTree, parents.count, &parents), "fixup")
        let tip = try replay(repo, target: target, newTarget: newTarget, committer: sig!)
        try moveHead(repo, to: tip, message: "fixup: \(shortOid(git_commit_id(target)))")

        // the staged changes now live in HEAD: bring the index in line (working files stay as they are)
        let newHead = try peelCommit(repo, "HEAD")
        defer { git_commit_free(newHead) }
        try check(git_reset(repo, newHead, GIT_RESET_MIXED, nil), "fixup")
    }

    // MARK: Rebase

    static func rebase(_ repo: Repo, onto upstream: String) throws {
        let up = try annotated(repo, upstream)
        defer { git_annotated_commit_free(up) }
        var opts = git_rebase_options()
        try check(git_rebase_options_init(&opts, UInt32(GIT_REBASE_OPTIONS_VERSION)), "rebase")
        var rb: OpaquePointer?
        try check(git_rebase_init(&rb, repo, nil, up, nil, &opts), "rebase")
        defer { git_rebase_free(rb) }
        try runRebase(repo, rb!)
    }

    static func rebaseContinue(_ repo: Repo) throws {
        var rb: OpaquePointer?
        try check(git_rebase_open(&rb, repo, nil), "rebase")
        defer { git_rebase_free(rb) }
        if try withIndexNoWrite(repo, { git_index_has_conflicts($0) == 1 }) { throw conflictError("rebase") }
        var committer: UnsafeMutablePointer<git_signature>?
        try check(git_signature_default(&committer, repo), "rebase")
        defer { git_signature_free(committer) }
        var oid = git_oid()
        let rc = git_rebase_commit(&oid, rb, nil, committer, nil, nil)
        if rc != Int32(GIT_EAPPLIED.rawValue) { try check(rc, "rebase") }   // already applied: skip
        try runRebase(repo, rb!)
    }

    static func rebaseAbort(_ repo: Repo) throws {
        var rb: OpaquePointer?
        try check(git_rebase_open(&rb, repo, nil), "rebase")
        defer { git_rebase_free(rb) }
        try check(git_rebase_abort(rb), "rebase --abort")
    }

    private static func runRebase(_ repo: Repo, _ rb: OpaquePointer) throws {
        var committer: UnsafeMutablePointer<git_signature>?
        try check(git_signature_default(&committer, repo), "rebase")
        defer { git_signature_free(committer) }
        while true {
            var op: UnsafeMutablePointer<git_rebase_operation>?
            let rc = git_rebase_next(&op, rb)
            if rc == Int32(GIT_ITEROVER.rawValue) { break }
            try check(rc, "rebase")
            if try withIndexNoWrite(repo, { git_index_has_conflicts($0) == 1 }) { throw conflictError("rebase") }
            var oid = git_oid()
            let c = git_rebase_commit(&oid, rb, nil, committer, nil, nil)
            if c != Int32(GIT_EAPPLIED.rawValue) { try check(c, "rebase") }
        }
        try check(git_rebase_finish(rb, committer), "rebase")
    }

    // MARK: Misc ref operations

    static func checkoutDetached(_ repo: Repo, _ spec: String) throws {
        let commit = try peelCommit(repo, spec)
        defer { git_commit_free(commit) }
        var opts = git_checkout_options()
        try check(git_checkout_options_init(&opts, UInt32(GIT_CHECKOUT_OPTIONS_VERSION)), "checkout")
        opts.checkout_strategy = GIT_CHECKOUT_SAFE.rawValue
        try check(git_checkout_tree(repo, commit, &opts), "checkout")
        try check(git_repository_set_head_detached(repo, git_commit_id(commit)), "checkout")
    }

    /// `git checkout -b <name> --track <remote/branch>`
    static func trackRemoteBranch(_ repo: Repo, remoteBranch: String, localName: String) throws {
        try createBranch(repo, localName, from: remoteBranch)
        var ref: OpaquePointer?
        try check(git_branch_lookup(&ref, repo, localName, GIT_BRANCH_LOCAL), "branch")
        defer { git_reference_free(ref) }
        try check(git_branch_set_upstream(ref, remoteBranch), "branch")
        try checkout(repo, branch: localName)
    }

    static func setRemoteURL(_ repo: Repo, _ name: String, url: String) throws {
        try check(git_remote_set_url(repo, name, url), "remote")
    }

    static func pushRefspecs(_ repo: Repo, remote name: String, specs: [String],
                             credentials: @escaping CredentialProvider) throws {
        var remote: OpaquePointer?
        try check(git_remote_lookup(&remote, repo, name), "push")
        defer { git_remote_free(remote) }
        try withCallbacks(credentials) { cb in
            var opts = git_push_options()
            try check(git_push_options_init(&opts, UInt32(GIT_PUSH_OPTIONS_VERSION)), "push")
            opts.callbacks = cb
            try withPathspec(specs) { refspecs in try check(git_remote_push(remote, &refspecs, &opts), "push") }
        }
    }

    /// Pre-filled message for an in-progress merge / cherry-pick / revert, if libgit2 wrote one.
    static func pendingMessage(_ repo: Repo) -> String? {
        var buf = git_buf()
        defer { git_buf_dispose(&buf) }
        guard git_repository_message(&buf, repo) == 0, let p = buf.ptr else { return nil }
        let text = String(cString: p).trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }
}
