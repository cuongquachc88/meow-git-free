# Meow Git — native macOS (Swift)

SwiftUI app, macOS 14+. Git runs in-process on [libgit2](https://libgit2.org) 1.9.2, vendored through SwiftPM (no system git needed).

Auth: HTTPS uses a personal access token per account, kept in the Keychain (**Settings → Accounts**, ⌘,). SSH remotes use the system `ssh` and your ssh-agent. libgit2 does not read git's credential helpers, so tokens saved by `git credential-osxkeychain` are not picked up.

```bash
brew install xcodegen
xcodegen generate
open MeowGit.xcodeproj
swift test --package-path Packages/MeowGitCore
```

`MeowGit.xcodeproj` is generated from `project.yml` and git-ignored.

## Features

| Area | Status |
| --- | --- |
| Open / clone / init repo, recents, `--open <path>` | ✅ |
| Commit history + continuous lane graph, ref chips, search, commit diff | ✅ |
| Branches: create, checkout (incl. remote → tracking), rename, delete, merge, rebase | ✅ |
| Stage / unstage / discard, commit, amend | ✅ |
| Merge, rebase, cherry-pick, revert, reset (soft/mixed/hard), abort | ✅ |
| Merge conflict resolver (ours / theirs / both / hand-edited result) | ✅ |
| Stash (save, pop, drop), tags (create, delete, push, delete on remote) | ✅ |
| Fetch / pull / push / force push, delete remote branch | ✅ HTTPS token + SSH |
| Remotes editor, Git config editor (global + local), submodules (list, update) | ✅ |
| Files browser at HEAD + blame | ✅ |
| SSH keys: generate ed25519, copy public key, add to agent | ✅ |
| Keychain token storage per host | ✅ |
| Auto-refresh on file changes (FSEvents) | ✅ |
| Multiple accounts (GitHub/GitLab/Gitea/Bitbucket/Azure), per-repo account, missing-token indicator | ✅ |
| Create repo on GitHub/GitLab and push | ✅ |
| PRs, CI status, OAuth login | ⬜ |
| Git Flow panel, LFS, interactive rebase | ⬜ |

Notes: force push uses `+refspec` (no `--force-with-lease`); `pull` is fetch + merge (no rebase option). libgit2 attributes lines you merged by hand to the merge commit in blame, unlike `git blame`.
