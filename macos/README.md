# Meow Git — native macOS (Swift)

SwiftUI app, macOS 14+. Git runs in-process on [libgit2](https://libgit2.org) 1.9.2, vendored through SwiftPM (no system git needed).

Auth: HTTPS uses a personal access token per host, kept in the Keychain (**Settings → Accounts**, ⌘,). SSH remotes use the system `ssh` and your ssh-agent. libgit2 does not read git's credential helpers, so tokens saved by `git credential-osxkeychain` are not picked up.

```bash
brew install xcodegen
xcodegen generate
open MeowGit.xcodeproj
swift test --package-path Packages/MeowGitCore
```

`MeowGit.xcodeproj` is generated from `project.yml` and git-ignored.

## Parity with `cross-platform/`

| Area | Status |
| --- | --- |
| Open repo, recents | ✅ |
| Commit history + lane graph, commit diff | ✅ |
| Branches (create, checkout, delete, rename, merge) | ✅ |
| Stage / unstage / discard, commit, amend | ✅ (amend: core only) |
| Stash, tags | ✅ |
| Fetch / pull / push, clone | ✅ HTTPS token + SSH; clone/init core only, no UI |
| Cherry-pick, revert, reset, abort merge | ✅ (reset/abort: core only) |
| Token storage (Keychain) | ✅ |
| Merge conflict editor | ⬜ conflicts are detected and reported, no resolver UI |
| Rebase, blame, submodules, LFS | ⬜ |
| Create repo on GitHub/GitLab, PRs, CI status | ⬜ |
| SSH key generation | ⬜ |

Notes: force push uses `+refspec` (no `--force-with-lease`); `pull` is fetch + merge (no rebase option).
