# Architecture

Meow Git is a native macOS app: SwiftUI for the UI and a local Swift package, `MeowGitCore`, that talks to Git through libgit2.

## Layout

```
macos/
├── project.yml                  # XcodeGen spec (the .xcodeproj is generated, git-ignored)
├── MeowGit/                     # App target
│   ├── App/                     # MeowGitApp (scenes, menus), RepoStore (state), FSWatcher
│   └── Views/                   # Root, Welcome, Sidebar, Detail, History, Changes, Files, Sheets, Settings…
├── Packages/MeowGitCore/        # SwiftPM library + tests
│   └── Sources/MeowGitCore/
│       ├── Git2.swift           # all libgit2 C calls (synchronous)
│       ├── GitClient.swift      # async, Sendable facade over Git2
│       ├── Models.swift         # Codable/Sendable value types
│       ├── GraphLayout.swift    # commit lane layout
│       ├── Accounts.swift       # accounts, per-repo choice, credential lookup
│       ├── HostAPI.swift        # GitHub / GitLab REST (verify, orgs, create repo)
│       ├── TokenStore.swift     # Keychain
│       └── SSHKeys.swift        # ssh-keygen / ssh-add helpers
└── scripts/                     # make-dmg.sh (release build), e2e.sh (smoke test)
```

## Data flow

`RepoStore` (`@Observable`, `@MainActor`) owns UI state. Views call its actions; each action awaits a `GitClient` method, which runs the libgit2 call on a detached task and returns plain models. After a mutation the store reloads. An FSEvents watcher triggers a debounced refresh when files change.

## Auth

- HTTPS: a personal access token per account in the Keychain. `AccountStore` picks the credential for a host: the account chosen for the repo, else the first account for that host, else a legacy per-host token. libgit2 does not read git credential helpers.
- SSH: libgit2's exec transport uses the system `ssh`, so ssh-agent works.

## Testing

- `swift test --package-path macos/Packages/MeowGitCore` — core tests (local repos and bare remotes, mocked HTTP for host APIs).
- `macos/scripts/e2e.sh "<Meow Git.app>"` — launches the built app on a throwaway repo across the tabs and fails on a crash or missing window.
