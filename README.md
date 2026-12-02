# Meow Git

A fast, native Git GUI for macOS. Swift + SwiftUI, with Git running in-process on [libgit2](https://libgit2.org) — no system `git` required.

![platform](https://img.shields.io/badge/platform-macOS%2014%2B-informational)
![license](https://img.shields.io/badge/license-MIT-green)

> Status: early-stage / pre-1.0. Core Git workflows work end to end; expect rough edges.

## Features

- **Repositories** — open, clone, init; recent list with quick switcher (⌘P)
- **History** — continuous lane graph, ref chips, search, commit diff (expandable, hideable pane)
- **Branches** — create, checkout (remote → tracking), rename, delete, merge, rebase
- **Staging & commits** — stage/unstage/discard, commit, amend, stash
- **Merge / rebase / cherry-pick / revert / reset** — with a conflict resolver (ours / theirs / both / hand-edited)
- **Remotes & sync** — fetch, pull, push to `origin`, force push, remotes editor
- **Tags** — create, delete, push, copy name
- **Accounts** — multiple GitHub / GitLab / Gitea / Bitbucket / Azure accounts, chosen per repo; tokens in the Keychain; create a GitHub/GitLab repo and push from the app
- **SSH keys** — generate ed25519, copy public key, add to ssh-agent
- **Files** — browse the tree at HEAD, blame
- **Submodules**, Git config editor (global + local), auto-refresh on file changes

## Install

Download the latest `Meow-Git-<version>.dmg` from [Releases](../../releases), open it, and drag **Meow Git** to Applications. Builds that are not notarized need right-click → Open on first launch.

## Build from source

```bash
brew install xcodegen
cd macos
xcodegen generate                                  # creates MeowGit.xcodeproj from project.yml
open MeowGit.xcodeproj                             # ⌘R to run
swift test --package-path Packages/MeowGitCore     # core library tests
```

Make a universal DMG locally: `macos/scripts/make-dmg.sh 0.2.0`. See [docs/BUILD.md](docs/BUILD.md) and [macos/README.md](macos/README.md).

## Releasing

Pushing a tag matching `release-v*.*.*` triggers [`.github/workflows/release.yml`](.github/workflows/release.yml): it runs the unit tests, builds a universal (Apple Silicon + Intel) app, packages `Meow-Git-<version>.dmg` and attaches it, with a SHA-256, to a GitHub Release.

```bash
git tag release-v0.2.0
git push origin release-v0.2.0
```

## Documentation

- [Architecture](docs/ARCHITECTURE.md) — layout, core library, data flow
- [Build & Release](docs/BUILD.md) — local builds, DMG, CI pipeline, signing
- [Development guide](docs/DEVELOPMENT.md) — testing and conventions

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md).

## License

[MIT](LICENSE)
