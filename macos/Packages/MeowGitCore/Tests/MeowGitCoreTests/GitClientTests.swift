import XCTest
@testable import MeowGitCore

final class GitClientTests: XCTestCase {
    private func makeRepo() async throws -> GitClient {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("meowgit-\(UUID().uuidString)").path
        let repo = try await GitClient.initRepo(path: dir)
        _ = try GitProcess.run(["config", "user.name", "Test"], in: dir)
        _ = try GitProcess.run(["config", "user.email", "t@example.com"], in: dir)
        _ = try GitProcess.run(["checkout", "-q", "-b", "main"], in: dir)
        return repo
    }

    private func write(_ repo: GitClient, _ file: String, _ text: String) throws {
        try text.write(toFile: repo.path + "/" + file, atomically: true, encoding: .utf8)
    }

    func testStatusStageCommitLog() async throws {
        let repo = try await makeRepo()
        try write(repo, "a.txt", "hello\n")
        var st = try await repo.status()
        XCTAssertEqual(st.map(\.path), ["a.txt"])
        XCTAssertEqual(st[0].unstaged, .untracked)

        try await repo.stage("a.txt")
        st = try await repo.status()
        XCTAssertEqual(st[0].staged, .added)

        try await repo.commit(message: "first\n\nbody line")
        let log = try await repo.log()
        XCTAssertEqual(log.count, 1)
        XCTAssertEqual(log[0].summary, "first")
        XCTAssertEqual(log[0].message, "first\n\nbody line")
        XCTAssertEqual(log[0].authorName, "Test")
        XCTAssertTrue(log[0].parentIds.isEmpty)
    }

    func testEmptyRepoLogIsEmpty() async throws {
        let repo = try await makeRepo()
        let log = try await repo.log()
        XCTAssertTrue(log.isEmpty)
    }

    func testDiffAndUnstage() async throws {
        let repo = try await makeRepo()
        try write(repo, "a.txt", "one\ntwo\nthree\n")
        try await repo.stageAll()
        try await repo.commit(message: "init")
        try write(repo, "a.txt", "one\nTWO\nthree\nfour\n")

        let diffs = try await repo.diffWorkdir()
        XCTAssertEqual(diffs.count, 1)
        XCTAssertEqual(diffs[0].newPath, "a.txt")
        let lines = diffs[0].hunks[0].lines
        XCTAssertEqual(lines.filter { $0.origin == .addition }.map(\.content), ["TWO", "four"])
        XCTAssertEqual(lines.filter { $0.origin == .deletion }.map(\.content), ["two"])
        XCTAssertEqual(lines.first { $0.origin == .addition }?.newLineno, 2)

        try await repo.stage("a.txt")
        var st = try await repo.status()
        XCTAssertEqual(st[0].staged, .modified)
        try await repo.unstage("a.txt")
        st = try await repo.status()
        XCTAssertNil(st[0].staged)
        XCTAssertEqual(st[0].unstaged, .modified)
    }

    func testBranchesAndCheckout() async throws {
        let repo = try await makeRepo()
        try write(repo, "a.txt", "x\n")
        try await repo.stageAll()
        try await repo.commit(message: "init")
        try await repo.createBranch("feature")
        try await repo.checkout("feature")

        let branches = try await repo.branches()
        XCTAssertEqual(Set(branches.map(\.name)), ["main", "feature"])
        XCTAssertEqual(branches.first(where: \.isHead)?.name, "feature")
        let info = try await repo.info()
        XCTAssertEqual(info.headBranch, "feature")
    }

    func testTagsAndStash() async throws {
        let repo = try await makeRepo()
        try write(repo, "a.txt", "x\n")
        try await repo.stageAll()
        try await repo.commit(message: "init")
        try await repo.createTag("v1", message: "release")
        try await repo.createTag("light")
        let tags = try await repo.tags()
        XCTAssertEqual(Set(tags.map(\.name)), ["v1", "light"])

        try write(repo, "a.txt", "changed\n")
        try await repo.stashSave(message: "wip")
        var stashes = try await repo.stashList()
        XCTAssertEqual(stashes.count, 1)
        XCTAssertTrue(stashes[0].message.contains("wip"))
        try await repo.stashDrop(0)
        stashes = try await repo.stashList()
        XCTAssertTrue(stashes.isEmpty)
    }

    func testAmendDiscardDeleteRenameRemote() async throws {
        let repo = try await makeRepo()
        try write(repo, "a.txt", "x\n")
        try await repo.stageAll()
        try await repo.commit(message: "init")
        try await repo.commit(message: "reworded", amend: true)
        var log = try await repo.log()
        XCTAssertEqual(log.count, 1)
        XCTAssertEqual(log[0].summary, "reworded")

        try write(repo, "a.txt", "dirty\n")
        try await repo.discard("a.txt")
        XCTAssertEqual(try String(contentsOfFile: repo.path + "/a.txt", encoding: .utf8), "x\n")

        try FileManager.default.removeItem(atPath: repo.path + "/a.txt")
        try await repo.stage("a.txt")
        var st = try await repo.status()
        XCTAssertEqual(st.first?.staged, .deleted)
        try await repo.unstage("a.txt")
        try await repo.discard("a.txt")
        st = try await repo.status()
        XCTAssertTrue(st.isEmpty)

        try await repo.createBranch("topic")
        try await repo.checkout("topic")
        try write(repo, "b.txt", "b\n")
        try await repo.stageAll()
        try await repo.commit(message: "on topic")
        try await repo.checkout("main")
        do { try await repo.deleteBranch("topic"); XCTFail("unmerged delete should fail") } catch {}
        try await repo.renameBranch("topic", to: "topic2")
        try await repo.deleteBranch("topic2", force: true)
        let names = try await repo.branches().map(\.name)
        XCTAssertEqual(names, ["main"])

        try await repo.addRemote("origin", url: "https://example.com/r.git")
        var remotes = try await repo.remotes()
        XCTAssertEqual(remotes.first?.url, "https://example.com/r.git")
        try await repo.removeRemote("origin")
        remotes = try await repo.remotes()
        XCTAssertTrue(remotes.isEmpty)

        try await repo.createTag("t1")
        try await repo.deleteTag("t1")
        let tags = try await repo.tags()
        XCTAssertTrue(tags.isEmpty)
        log = try await repo.log()
        XCTAssertEqual(log.count, 1)
    }

    func testCheckoutRefusesToClobberChanges() async throws {
        let repo = try await makeRepo()
        try write(repo, "a.txt", "1\n")
        try await repo.stageAll()
        try await repo.commit(message: "init")
        try await repo.createBranch("other")
        try await repo.checkout("other")
        try write(repo, "a.txt", "2\n")
        try await repo.stageAll()
        try await repo.commit(message: "change")
        try await repo.checkout("main")
        try await repo.createBranch("other2", from: "other")
        try write(repo, "a.txt", "local edit\n")
        do { try await repo.checkout("other2"); XCTFail("expected conflict") } catch {}
    }

    func testErrorSurfacesStderr() async throws {
        let repo = try await makeRepo()
        do {
            try await repo.checkout("nope")
            XCTFail("expected failure")
        } catch let e as GitError {
            XCTAssertFalse(e.localizedDescription.isEmpty)
        }
    }
}

final class SyncTests: XCTestCase {
    private func tmp(_ n: String) -> String {
        FileManager.default.temporaryDirectory.appendingPathComponent("meowgit-\(n)-\(UUID().uuidString)").path
    }
    private func configure(_ c: GitClient) throws {
        _ = try GitProcess.run(["config", "user.name", "T"], in: c.path)
        _ = try GitProcess.run(["config", "user.email", "t@e.com"], in: c.path)
    }
    private func write(_ c: GitClient, _ f: String, _ t: String) throws {
        try t.write(toFile: c.path + "/" + f, atomically: true, encoding: .utf8)
    }
    private func noCreds() -> CredentialProvider { { _ in nil } }

    /// bare origin + two clones (a, b) with one commit on main
    private func fixture() async throws -> (GitClient, GitClient) {
        let origin = tmp("origin")
        _ = try await GitClient.initRepo(path: origin, bare: true)
        _ = try GitProcess.run(["symbolic-ref", "HEAD", "refs/heads/main"], in: origin)
        let a = try await GitClient.clone(url: origin, to: tmp("a"), credentials: noCreds())
        try configure(a)
        _ = try GitProcess.run(["symbolic-ref", "HEAD", "refs/heads/main"], in: a.path)   // cloned an empty remote
        try write(a, "f.txt", "1\n")
        try await a.stageAll()
        try await a.commit(message: "c1")
        try await a.push(remote: "origin", branch: "main")
        let b = try await GitClient.clone(url: origin, to: tmp("b"), credentials: noCreds())
        try configure(b)
        return (a, b)
    }

    func testPushFetchPullFastForward() async throws {
        let (a, b) = try await fixture()
        let branches = try await a.branches()
        XCTAssertEqual(branches.first { $0.name == "main" }?.upstream, "origin/main")

        try write(a, "g.txt", "2\n")
        try await a.stageAll()
        try await a.commit(message: "c2")
        try await a.push(remote: "origin", branch: "main")

        try await b.fetch()
        var bb = try await b.branches().first { $0.name == "main" }
        XCTAssertEqual(bb?.behind, 1)
        try await b.pull(remote: "origin", branch: "main")
        bb = try await b.branches().first { $0.name == "main" }
        XCTAssertEqual(bb?.behind, 0)
        XCTAssertTrue(FileManager.default.fileExists(atPath: b.path + "/g.txt"))
        let log = try await b.log()
        XCTAssertEqual(log.map(\.summary), ["c2", "c1"])
    }

    func testForceWithLease() async throws {
        let (a, b) = try await fixture()
        // b pushes a commit a hasn't fetched → lease must fail and nothing is overwritten
        try write(b, "other.txt", "x\n"); try await b.stageAll(); try await b.commit(message: "theirs")
        try await b.push(remote: "origin", branch: "main")
        try write(a, "mine.txt", "y\n"); try await a.stageAll(); try await a.commit(message: "mine")
        do { try await a.pushForceWithLease(remote: "origin", branch: "main"); XCTFail("expected stale-info error") }
        catch { XCTAssertTrue("\(error)".contains("Stale info") || (error as? GitError)?.stderr.contains("Stale info") == true) }
        try await b.fetch()
        let remoteLog = try await b.log(); XCTAssertEqual(remoteLog.first?.summary, "theirs")
        // after a has fetched, the lease holds and the force push goes through
        try await a.fetch()
        try await a.pushForceWithLease(remote: "origin", branch: "main")
        try await b.fetch()
        let bb = try await b.branches().first { $0.name == "main" }
        XCTAssertEqual(bb?.behind, 1)
    }

    func testPushUpToCommit() async throws {
        let (a, b) = try await fixture()
        try write(a, "g.txt", "2\n"); try await a.stageAll(); try await a.commit(message: "c2")
        let c2 = try await a.log().first!
        try write(a, "g.txt", "3\n"); try await a.stageAll(); try await a.commit(message: "c3")
        try await a.pushCommit(c2.id, remote: "origin", branch: "main")
        try await b.fetch()
        try await b.pull(remote: "origin", branch: "main")
        let log = try await b.log()
        XCTAssertEqual(log.map(\.summary), ["c2", "c1"])   // c3 stayed local
    }

    /// Opt-in (needs network): `MEOW_NET=1 swift test --filter testHTTPSClonePublicRepo`
    func testHTTPSClonePublicRepo() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["MEOW_NET"] == "1")
        let c = try await GitClient.clone(url: "https://github.com/octocat/Hello-World.git", to: tmp("net"), credentials: noCreds())
        let log = try await c.log(max: 5)
        XCTAssertFalse(log.isEmpty)
        try await c.fetch()
    }

    func testMissingTokenReportsHost() async throws {
        let c = try await GitClient.initRepo(path: tmp("x"))
        try configure(c)
        try await c.addRemote("origin", url: "https://example.invalid/r.git")
        do { try await c.fetch("origin"); XCTFail() } catch let e as GitError {
            XCTAssertFalse(e.localizedDescription.isEmpty)
        }
    }

    func testNormalMergeAndConflictAbort() async throws {
        let (a, _) = try await fixture()
        try await a.createBranch("side")
        try await a.checkout("side")
        try write(a, "side.txt", "s\n")
        try await a.stageAll()
        try await a.commit(message: "side")
        try await a.checkout("main")
        try write(a, "main.txt", "m\n")
        try await a.stageAll()
        try await a.commit(message: "main work")
        try await a.merge("side")
        var log = try await a.log()
        XCTAssertEqual(log[0].parentIds.count, 2)
        XCTAssertTrue(FileManager.default.fileExists(atPath: a.path + "/side.txt"))
        var info = try await a.info()
        XCTAssertEqual(info.state, "clean")

        // conflict: both change f.txt
        try await a.createBranch("c1", from: "HEAD")
        try await a.checkout("c1")
        try write(a, "f.txt", "from c1\n")
        try await a.stageAll()
        try await a.commit(message: "c1 edit")
        try await a.checkout("main")
        try write(a, "f.txt", "from main\n")
        try await a.stageAll()
        try await a.commit(message: "main edit")
        do { try await a.merge("c1"); XCTFail("expected conflict") } catch {}
        info = try await a.info()
        XCTAssertEqual(info.state, "merge")
        let st = try await a.status()
        XCTAssertEqual(st.first { $0.path == "f.txt" }?.unstaged, .conflicted)
        try await a.abortMerge()
        info = try await a.info()
        XCTAssertEqual(info.state, "clean")
        XCTAssertEqual(try String(contentsOfFile: a.path + "/f.txt", encoding: .utf8), "from main\n")
        log = try await a.log()
        XCTAssertEqual(log[0].summary, "main edit")
    }

    func testCherryPickRevertResetStash() async throws {
        let (a, _) = try await fixture()
        try await a.createBranch("feat")
        try await a.checkout("feat")
        try write(a, "p.txt", "p\n")
        try await a.stageAll()
        try await a.commit(message: "add p")
        let pick = try await a.log()[0]
        try await a.checkout("main")
        try write(a, "m.txt", "m\n")
        try await a.stageAll()
        try await a.commit(message: "main moves on")

        try await a.cherryPick(pick.id)
        var log = try await a.log()
        XCTAssertEqual(log[0].summary, "add p")
        XCTAssertEqual(log[0].authorName, pick.authorName)
        XCTAssertNotEqual(log[0].id, pick.id)

        try await a.revert(log[0].id)
        log = try await a.log()
        XCTAssertEqual(log[0].summary, "Revert \"add p\"")
        XCTAssertFalse(FileManager.default.fileExists(atPath: a.path + "/p.txt"))

        try write(a, "f.txt", "dirty\n")
        try write(a, "new.txt", "n\n")
        try await a.stashSave(message: "wip")
        var stashes = try await a.stashList()
        XCTAssertEqual(stashes.count, 1)
        var st = try await a.status()
        XCTAssertTrue(st.isEmpty)
        try await a.stashPop(0)
        stashes = try await a.stashList()
        XCTAssertTrue(stashes.isEmpty)
        st = try await a.status()
        XCTAssertEqual(Set(st.map(\.path)), ["f.txt", "new.txt"])

        try await a.reset(to: "HEAD~3", mode: "hard")
        log = try await a.log()
        XCTAssertEqual(log.map(\.summary), ["c1"])
    }
}

final class FeatureTests: XCTestCase {
    private func tmp(_ n: String) -> String {
        FileManager.default.temporaryDirectory.appendingPathComponent("meowgit-\(n)-\(UUID().uuidString)").path
    }
    private func makeRepo() async throws -> GitClient {
        let r = try await GitClient.initRepo(path: tmp("f"))
        _ = try GitProcess.run(["checkout", "-q", "-b", "main"], in: r.path)
        try await r.setConfig(.local, key: "user.name", value: "T")
        try await r.setConfig(.local, key: "user.email", value: "t@e.com")
        return r
    }
    private func write(_ c: GitClient, _ f: String, _ t: String) throws {
        let full = c.path + "/" + f
        try FileManager.default.createDirectory(atPath: (full as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        try t.write(toFile: full, atomically: true, encoding: .utf8)
    }
    private func commitAll(_ c: GitClient, _ m: String) async throws {
        try await c.stageAll(); try await c.commit(message: m)
    }

    func testGlobalConfigReadableWithoutRepo() async throws {
        let notARepo = GitClient(path: NSTemporaryDirectory())
        _ = try await notARepo.config(.global)   // must not throw "not a repository"
    }

    func testConfigRoundTrip() async throws {
        let r = try await makeRepo()
        try await r.setConfig(.local, key: "core.editor", value: "vim")
        var e = try await r.config(.local)
        XCTAssertEqual(e.first { $0.key == "core.editor" }?.value, "vim")
        try await r.unsetConfig(.local, key: "core.editor")
        e = try await r.config(.local)
        XCTAssertNil(e.first { $0.key == "core.editor" })
    }

    func testConflictResolveAndTreeBlobBlame() async throws {
        let r = try await makeRepo()
        try write(r, "dir/f.txt", "base\n")
        try await commitAll(r, "base")
        try await r.createBranch("other"); try await r.checkout("other")
        try write(r, "dir/f.txt", "theirs\n"); try await commitAll(r, "theirs")
        try await r.checkout("main")
        try write(r, "dir/f.txt", "ours\n"); try await commitAll(r, "ours")
        do { try await r.merge("other"); XCTFail() } catch {}

        let c = try await r.conflicts()
        XCTAssertEqual(c.count, 1)
        XCTAssertEqual(c[0].path, "dir/f.txt")
        XCTAssertEqual(c[0].ours, "ours\n"); XCTAssertEqual(c[0].theirs, "theirs\n"); XCTAssertEqual(c[0].ancestor, "base\n")
        try await r.resolve("dir/f.txt", with: .both)
        let left = try await r.conflicts()
        XCTAssertTrue(left.isEmpty)
        let pending = try await r.pendingMessage()
        XCTAssertTrue(pending?.hasPrefix("Merge") ?? false)
        try await r.commit(message: "merged")
        let merged = try await r.log()[0]
        XCTAssertEqual(merged.parentIds.count, 2)
        let st = try await r.info()
        XCTAssertEqual(st.state, "clean")
        let paths = try await r.tree().map(\.path)
        XCTAssertEqual(paths, ["dir", "dir/f.txt"])
        let blob = try await r.blob(path: "dir/f.txt")
        XCTAssertEqual(blob, .text("ours\ntheirs\n"))
        let blame = try await r.blame(path: "dir/f.txt")
        XCTAssertEqual(blame.map(\.content), ["ours", "theirs"])
        XCTAssertEqual(blame.first?.summary, "ours")   // libgit2 attributes lines merged in by hand to the merge commit
    }

    func testRebaseAndDetachedAndRemoteRefs() async throws {
        let r = try await makeRepo()
        try write(r, "a.txt", "a\n"); try await commitAll(r, "base")
        try await r.createBranch("topic"); try await r.checkout("topic")
        try write(r, "t.txt", "t\n"); try await commitAll(r, "topic work")
        try await r.checkout("main")
        try write(r, "m.txt", "m\n"); try await commitAll(r, "main work")
        try await r.checkout("topic")
        try await r.rebase(onto: "main")
        let log = try await r.log().map(\.summary)
        XCTAssertEqual(log, ["topic work", "main work", "base"])
        let info = try await r.info()
        XCTAssertEqual(info.state, "clean")
        XCTAssertEqual(info.headBranch, "topic")

        let head = try await r.log()[1].id
        try await r.checkoutDetached(head)
        let det = try await r.info()
        XCTAssertNil(det.headBranch)

        // delete refs on a local bare "remote"
        try await r.checkout("main")
        let bare = tmp("bare")
        _ = try await GitClient.initRepo(path: bare, bare: true)
        try await r.addRemote("origin", url: bare)
        try await r.push(remote: "origin", branch: "main")
        try await r.push(remote: "origin", branch: "topic")
        try await r.createTag("v1")
        try await r.pushTag(remote: "origin", tag: "v1")
        let remoteRefs = try GitProcess.run(["for-each-ref", "--format=%(refname)"], in: bare)
        XCTAssertTrue(remoteRefs.contains("refs/tags/v1") && remoteRefs.contains("refs/heads/topic"))
        try await r.deleteRemoteTag(remote: "origin", tag: "v1")
        try await r.deleteRemoteBranch(remote: "origin", branch: "topic")
        let after = try GitProcess.run(["for-each-ref", "--format=%(refname)"], in: bare)
        XCTAssertFalse(after.contains("refs/tags/v1") || after.contains("refs/heads/topic"))

        try await r.fetch()
        try await r.trackRemoteBranch("origin/main", as: "main-copy")
        let b = try await r.branches().first { $0.name == "main-copy" }
        XCTAssertEqual(b?.upstream, "origin/main")
    }

    func testSSHKeygen() throws {
        let path = tmp("key")
        let pub = try SSHKeys.generate(path: path, comment: "test@meow")
        XCTAssertTrue(pub.hasPrefix("ssh-ed25519 "))
        XCTAssertThrowsError(try SSHKeys.generate(path: path, comment: "again"))
        XCTAssertEqual(SSHKeys.existingKeys(in: (path as NSString).deletingLastPathComponent).contains(path), true)
        try? FileManager.default.removeItem(atPath: path)
        try? FileManager.default.removeItem(atPath: path + ".pub")
    }
}

final class GraphTests: XCTestCase {
    func testGraphLanes() {
        func c(_ id: String, _ parents: [String]) -> CommitInfo {
            CommitInfo(id: id, message: id, summary: id, authorName: "", authorEmail: "", authorTime: .now,
                       committerName: "", committerEmail: "", committerTime: .now, parentIds: parents)
        }
        // merge M(p: A, B); A -> R; B -> R
        let rows = GraphLayout.build([c("M", ["A", "B"]), c("A", ["R"]), c("B", ["R"]), c("R", [])])
        XCTAssertEqual(rows.map(\.lane), [0, 0, 1, 0])
        XCTAssertEqual(GraphLayout.laneCount(rows), 2)
        XCTAssertEqual(rows[1].passLanes, [1])        // lane 1 (B) runs straight through A's row
        XCTAssertEqual(rows[2].parentLanes.map(\.lane), [0])   // B's line bends back into lane 0 toward R
        XCTAssertTrue(rows[3].mergingLanes.isEmpty)
        XCTAssertFalse(rows[0].hasIncoming)
    }

    func testBinaryFileDiff() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("meowgit-bin-\(UUID().uuidString)").path
        let repo = try await GitClient.initRepo(path: dir)
        _ = try GitProcess.run(["config", "user.name", "T"], in: dir)
        _ = try GitProcess.run(["config", "user.email", "t@e.com"], in: dir)
        try Data([0, 1, 2, 0, 255]).write(to: URL(fileURLWithPath: dir + "/b.bin"))
        try await repo.stageAll()
        let d = try await repo.diffStaged()
        XCTAssertEqual(d.count, 1)
        XCTAssertTrue(d[0].isBinary)
    }
}

final class AccountTests: XCTestCase {
    func testAccountSelectionPerRepo() throws {
        let d = UserDefaults(suiteName: "meow-test-\(UUID().uuidString)")!
        let s = AccountStore(defaults: d, keychainPrefix: UUID().uuidString)
        let a = try s.add(Account(provider: .github, host: "GitHub.com", username: "alice"), token: "ta")
        let b = try s.add(Account(provider: .github, host: "github.com", username: "bob"), token: "tb")
        XCTAssertEqual(s.accounts.count, 2)
        XCTAssertEqual(s.credential(host: "github.com", repo: "/r1")?.token, "ta")   // first for host
        s.select(accountId: b.id, forRepo: "/r1")
        XCTAssertEqual(s.credential(host: "github.com", repo: "/r1")?.token, "tb")
        XCTAssertEqual(s.credential(host: "github.com", repo: "/r2")?.token, "ta")
        XCTAssertNil(s.credential(host: "gitlab.com", repo: "/r1").flatMap { $0.token == "ta" ? $0 : nil })
        s.remove(b)
        XCTAssertEqual(s.credential(host: "github.com", repo: "/r1")?.token, "ta")
        XCTAssertFalse(s.hasToken(b)); XCTAssertTrue(s.hasToken(a))
    }
}

final class HostAPITests: XCTestCase {
    final class Mock: URLProtocol {
        nonisolated(unsafe) static var handler: ((URLRequest) -> (Int, String))?
        override class func canInit(with request: URLRequest) -> Bool { true }
        override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
        override func startLoading() {
            let (code, body) = Mock.handler!(request)
            let resp = HTTPURLResponse(url: request.url!, statusCode: code, httpVersion: nil, headerFields: nil)!
            client?.urlProtocol(self, didReceive: resp, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data(body.utf8)); client?.urlProtocolDidFinishLoading(self)
        }
        override func stopLoading() {}
    }
    private func session() -> URLSession {
        let c = URLSessionConfiguration.ephemeral; c.protocolClasses = [Mock.self]; return URLSession(configuration: c)
    }

    func testGitHubCreateAndVerify() async throws {
        let api = HostAPI(account: Account(provider: .github, host: "github.com", username: "a"), token: "tok", session: session())
        Mock.handler = { req in
            XCTAssertEqual(req.value(forHTTPHeaderField: "Authorization"), "Bearer tok")
            if req.url!.path == "/user" { return (200, #"{"login":"alice"}"#) }
            XCTAssertEqual(req.url!.path, "/orgs/acme/repos")
            return (201, #"{"clone_url":"https://github.com/acme/x.git","html_url":"https://github.com/acme/x"}"#)
        }
        let login = try await api.verify(); XCTAssertEqual(login, "alice")
        let r = try await api.createRepository(name: "x", isPrivate: true, org: HostOrg(id: "acme", name: "acme"))
        XCTAssertEqual(r.cloneURL, "https://github.com/acme/x.git")
    }

    func testGitLabOrgsAndErrors() async throws {
        let api = HostAPI(account: Account(provider: .gitlab, host: "git.corp.io", username: "a"), token: "tok", session: session())
        Mock.handler = { req in
            XCTAssertEqual(req.url!.host, "git.corp.io"); XCTAssertEqual(req.value(forHTTPHeaderField: "PRIVATE-TOKEN"), "tok")
            return req.url!.path.hasSuffix("/groups") ? (200, #"[{"id":7,"full_path":"team/sub"}]"#) : (401, #"{"message":"401 Unauthorized"}"#)
        }
        let orgs = try await api.organizations(); XCTAssertEqual(orgs, [HostOrg(id: "7", name: "team/sub")])
        do { _ = try await api.verify(); XCTFail("expected error") } catch let e as HostAPIError { XCTAssertEqual(e.status, 401) }
    }

    func testRemoteURLParsing() {
        XCTAssertEqual(RemoteURL.parse("git@github.com:o/r.git")?.path, "o/r")
        XCTAssertEqual(RemoteURL.parse("https://GitLab.com/g/sub/r.git")?.host, "gitlab.com")
        XCTAssertEqual(RemoteURL.parse("https://gitlab.com/g/sub/r.git")?.path, "g/sub/r")
        XCTAssertNil(RemoteURL.parse("/local/path"))
    }
}

final class RewriteTests: XCTestCase {
    private func makeRepo() async throws -> GitClient {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("meowgit-\(UUID().uuidString)").path
        let repo = try await GitClient.initRepo(path: dir)
        _ = try GitProcess.run(["config", "user.name", "Test"], in: dir)
        _ = try GitProcess.run(["config", "user.email", "t@example.com"], in: dir)
        _ = try GitProcess.run(["checkout", "-q", "-b", "main"], in: dir)
        return repo
    }
    private func write(_ c: GitClient, _ f: String, _ t: String) throws {
        try t.write(toFile: c.path + "/" + f, atomically: true, encoding: .utf8)
    }
    private func commit(_ c: GitClient, _ f: String, _ t: String, _ msg: String) async throws {
        try write(c, f, t); try await c.stageAll(); try await c.commit(message: msg)
    }
    private func git(_ c: GitClient, _ args: [String]) throws -> String {
        try GitProcess.run(args, in: c.path).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func testRewordMiddleCommit() async throws {
        let c = try await makeRepo()
        try await commit(c, "a.txt", "1\n", "c1")
        try await commit(c, "b.txt", "2\n", "c2")
        try await commit(c, "c.txt", "3\n", "c3")
        let before = try await c.log()
        let treeBefore = try git(c, ["rev-parse", "HEAD^{tree}"])

        try await c.reword(before[1].id, message: "c2 renamed\n\nwith body")

        let after = try await c.log()
        XCTAssertEqual(after.map(\.summary), ["c3", "c2 renamed", "c1"])
        XCTAssertEqual(after[1].message, "c2 renamed\n\nwith body")
        XCTAssertEqual(after[2].id, before[2].id)                 // below the target: untouched
        XCTAssertNotEqual(after[0].id, before[0].id)              // above: replayed
        XCTAssertEqual(after[0].authorName, "Test")
        XCTAssertEqual(try git(c, ["rev-parse", "HEAD^{tree}"]), treeBefore)
        let status = try await c.status()
        XCTAssertTrue(status.isEmpty)
    }

    func testRewordHeadAndRejectsUnknownCommit() async throws {
        let c = try await makeRepo()
        try await commit(c, "a.txt", "1\n", "c1")
        try await commit(c, "b.txt", "2\n", "c2")
        let log = try await c.log()
        try await c.reword(log[0].id, message: "c2 better")
        let after = try await c.log()
        XCTAssertEqual(after.map(\.summary), ["c2 better", "c1"])
        do { try await c.reword(String(repeating: "0", count: 40), message: "x"); XCTFail("expected error") } catch {}
    }

    func testFixupFoldsStagedChangeIntoOlderCommit() async throws {
        let c = try await makeRepo()
        try await commit(c, "a.txt", "1\n", "c1")
        try await commit(c, "b.txt", "2\n", "c2")
        try await commit(c, "c.txt", "3\n", "c3")
        let log = try await c.log()
        try write(c, "d.txt", "late\n"); try await c.stage("d.txt")
        try write(c, "c.txt", "3 edited, unstaged\n")

        try await c.fixup(into: log[2].id)                         // into c1

        let after = try await c.log()
        XCTAssertEqual(after.map(\.summary), ["c3", "c2", "c1"])
        XCTAssertTrue(try git(c, ["show", "--name-only", "--format=", after[2].id]).contains("d.txt"))
        XCTAssertEqual(try git(c, ["status", "--porcelain"]), "M c.txt")   // staged part consumed, unstaged kept
        XCTAssertEqual(try String(contentsOfFile: c.path + "/c.txt", encoding: .utf8), "3 edited, unstaged\n")
    }

    func testFixupConflictAndEmptyLeaveRepoUntouched() async throws {
        let c = try await makeRepo()
        try await commit(c, "a.txt", "1\n", "c1")
        try await commit(c, "a.txt", "2\n", "c2")
        let log = try await c.log()
        do { try await c.fixup(into: log[1].id); XCTFail("nothing staged") } catch {}

        try write(c, "a.txt", "3\n"); try await c.stage("a.txt")
        do { try await c.fixup(into: log[1].id); XCTFail("expected conflict") }
        catch { XCTAssertTrue("\(error)".contains("conflict") || (error as? GitError)?.stderr.contains("conflict") == true) }
        let same = try await c.log()
        XCTAssertEqual(same.map(\.id), log.map(\.id))
        XCTAssertEqual(try git(c, ["status", "--porcelain"]), "M  a.txt")
    }
}
